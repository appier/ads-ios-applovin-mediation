#import "MAAppierNativeAd.h"

NSString *const MAAppierNativeAdTapRecognizerName = @"MAAppierNativeAdTap";

/// How often the container's visibility is checked, matching AppierAds' own video view.
static const NSTimeInterval kImpressionPollInterval = 0.2;
/// A view at or below this alpha counts as invisible, matching AppierAds' own video view.
static const CGFloat kInvisibleAlpha = 0.01;

@interface MAAppierNativeAd ()
@property (nonatomic, strong) id<APRMaxNativeAdTracking> tracking;
@property (nonatomic, weak) id<MANativeAdAdapterDelegate> delegate;
@property (nonatomic, weak) UIView *container;
@property (nonatomic, strong, nullable) NSTimer *impressionTimer;
/// Every recognizer prepare installed, so a second prepare replaces them instead of stacking.
@property (nonatomic, strong) NSMutableArray<UITapGestureRecognizer *> *installedRecognizers;
@property (nonatomic, assign) BOOL prepared;
@property (nonatomic, assign) BOOL impressionRecorded;
@property (nonatomic, assign) BOOL destroyed;
@end

@implementation MAAppierNativeAd

- (instancetype)initWithTracking:(id<APRMaxNativeAdTracking>)tracking
                        delegate:(id<MANativeAdAdapterDelegate>)delegate {
    // makeVideoAdView is main-thread only; the adapter builds this ad on the main queue.
    UIView *videoView = tracking.hasVideoContent ? [tracking makeVideoAdView] : nil;

    self = [super initWithFormat:MAAdFormat.native builderBlock:^(MANativeAdBuilder *builder) {
        builder.title = tracking.title;
        builder.advertiser = @"Appier";
        builder.body = tracking.mainText;
        builder.callToAction = tracking.callToAction;
        if (tracking.iconImage) {
            builder.icon = [[MANativeAdImage alloc] initWithImage:tracking.iconImage];
        }
        builder.optionsView = [[UIImageView alloc] initWithImage:tracking.privacyInformationImage];
        if (videoView) {
            builder.mediaView = videoView;
            builder.mediaContentAspectRatio = tracking.mediationVideoAspectRatio;
        } else {
            UIImageView *imageView = [[UIImageView alloc] initWithImage:tracking.mainImage];
            // MAX gives the media view the size of the publisher's own, whatever the image's ratio.
            imageView.contentMode = UIViewContentModeScaleAspectFit;
            builder.mediaView = imageView;
        }
    }];
    if (self) {
        _tracking = tracking;
        _delegate = delegate;
        _installedRecognizers = [NSMutableArray array];
        _isAppActive = ^BOOL {
            return UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
        };
    }
    return self;
}

- (void)dealloc {
    [_impressionTimer invalidate];
}

#pragma mark - MANativeAd

- (BOOL)shouldPrepareViewForInteractionOnMainThread {
    return YES;
}

- (BOOL)prepareForInteractionClickableViews:(NSArray<UIView *> *)clickableViews withContainer:(UIView *)container {
    if (self.destroyed) {
        return NO;
    }

    [self removeInstalledRecognizers];

    UIView *mediaView = self.mediaView;
    UIView *optionsView = self.optionsView;
    BOOL isVideo = self.tracking.hasVideoContent;
    // The video view counts its own clicks and the options view is always the privacy click, so
    // neither they nor a view containing them gets an ad-click handler. MAX usually passes its
    // content views (mediaContentView, optionsContentView), which hold these views as subviews.
    NSMutableOrderedSet<UIView *> *adClickViews = [NSMutableOrderedSet orderedSet];
    for (UIView *view in clickableViews) {
        BOOL holdsVideo = isVideo && mediaView && [mediaView isDescendantOfView:view];
        BOOL holdsOptions = optionsView && [optionsView isDescendantOfView:view];
        if (!holdsVideo && !holdsOptions) {
            [adClickViews addObject:view];
        }
    }
    if (mediaView && !isVideo) {
        [adClickViews addObject:mediaView];
    }

    for (UIView *view in adClickViews) {
        [self installTapOnView:view];
    }
    if (optionsView) {
        [self installTapOnView:optionsView];
    }

    self.container = container;
    self.prepared = YES;
    [self startImpressionPolling];
    return YES;
}

#pragma mark - Clicks

- (void)installTapOnView:(UIView *)view {
    UITapGestureRecognizer *recognizer = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
    recognizer.name = MAAppierNativeAdTapRecognizerName;
    view.userInteractionEnabled = YES;
    [view addGestureRecognizer:recognizer];
    [self.installedRecognizers addObject:recognizer];
}

- (void)removeInstalledRecognizers {
    for (UITapGestureRecognizer *recognizer in self.installedRecognizers) {
        [recognizer.view removeGestureRecognizer:recognizer];
    }
    [self.installedRecognizers removeAllObjects];
}

- (void)handleTap:(UITapGestureRecognizer *)recognizer {
    if (self.destroyed) {
        return;
    }
    // The Appier ad reports the click back through onAdClickedRecorded, which the adapter
    // forwards to MAX; reporting it here as well would count it twice.
    UIView *view = recognizer.view;
    if (view != nil && view == self.optionsView) {
        [self.tracking clickPrivacyInformationViewWithSender:view];
    } else {
        [self.tracking clickAdViewWithSender:view];
    }
}

#pragma mark - Impression

- (void)startImpressionPolling {
    if (self.impressionTimer || self.impressionRecorded || self.destroyed) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    NSTimer *timer = [NSTimer timerWithTimeInterval:kImpressionPollInterval repeats:YES block:^(NSTimer *t) {
        [weakSelf evaluateImpression];
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    self.impressionTimer = timer;
}

- (void)stopImpressionPolling {
    [self.impressionTimer invalidate];
    self.impressionTimer = nil;
}

- (BOOL)shouldRecordImpression {
    return self.prepared && !self.impressionRecorded && !self.destroyed
        && self.isAppActive() && [self visibleRatioOfView:self.container] > 0;
}

- (void)evaluateImpression {
    if (![self shouldRecordImpression]) {
        return;
    }
    // After a busy main thread the timer can fire before a pending layout, which may still move the
    // container. Laying out runs the page's own code, so check everything again after it.
    [self.container.window layoutIfNeeded];
    if (![self shouldRecordImpression]) {
        return;
    }
    self.impressionRecorded = YES;
    [self stopImpressionPolling];
    [self.tracking recordImpression];
    [self.delegate didDisplayNativeAdWithExtraInfo:nil];
}

/// Fraction of the view's area inside its window, after clipping ancestors. 0 when the view or
/// any ancestor is hidden or at most kInvisibleAlpha. Occlusion by other views is not checked,
/// the same as AppierAds' own video view.
- (CGFloat)visibleRatioOfView:(nullable UIView *)view {
    UIWindow *window = view.window;
    if (!window || view.bounds.size.width <= 0 || view.bounds.size.height <= 0) {
        return 0;
    }
    CGRect rect = [view convertRect:view.bounds toView:window];
    if (rect.size.width <= 0 || rect.size.height <= 0) {
        return 0;
    }
    CGRect visible = CGRectIntersection(rect, window.bounds);
    for (UIView *ancestor = view; ancestor != nil; ancestor = ancestor.superview) {
        if (ancestor.isHidden || ancestor.alpha <= kInvisibleAlpha) {
            return 0;
        }
        if (ancestor.clipsToBounds) {
            visible = CGRectIntersection(visible, [ancestor convertRect:ancestor.bounds toView:window]);
        }
    }
    if (CGRectIsNull(visible) || CGRectIsEmpty(visible)) {
        return 0;
    }
    CGFloat ratio = (visible.size.width * visible.size.height) / (rect.size.width * rect.size.height);
    return MIN(1, MAX(0, ratio));
}

#pragma mark - Teardown

- (void)destroy {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self destroy]; });
        return;
    }
    if (self.destroyed) {
        return;
    }
    self.destroyed = YES;
    [self stopImpressionPolling];
    [self removeInstalledRecognizers];
    [self.tracking untrackAdView];
    [self.tracking teardownVideoAdView];
}

@end
