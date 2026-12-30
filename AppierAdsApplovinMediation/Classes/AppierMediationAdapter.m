#import "AppierMediationAdapter.h"
#import "MAAppierNativeAd.h"
@import AppierAds;

@interface APRNativeAd (APRMaxNativeAdTracking) <APRMaxNativeAdTracking>
@end

@implementation APRNativeAd (APRMaxNativeAdTracking)
@end

#define ADAPTER_VERSION @"2.0.0"

/// The error for a failed load, with the Appier reason as its message. MAX documents
/// `mediatedNetworkErrorMessage` for display failures only, so the reason does not go there.
static MAAdapterError *APRMaxLoadError(APRError *error) {
    return [MAAdapterError errorWithCode:MAAdapterError.errorCodeUnspecified errorString:error.description];
}

@interface APRInterstitialAdDelegate: NSObject<APRInterstitialAdDelegate>
@property (nonatomic, weak) AppierMediationAdapter *parentAdapter;
@property (nonatomic, strong) id<MAInterstitialAdapterDelegate> delegate;
- (instancetype)initWithParentAdapter:(AppierMediationAdapter *)parentAdapter andNotify:(id<MAInterstitialAdapterDelegate>)delegate;

@end

@interface APRAdViewDelegate: NSObject <APRBannerAdDelegate>
@property (nonatomic, weak) MAAdFormat *format;
@property (nonatomic, weak) AppierMediationAdapter *parentAdapter;
@property (nonatomic, strong) id<MAAdViewAdapterDelegate> delegate;
- (instancetype)initWithParentAdapter:(AppierMediationAdapter *)parentAdapter
                               format:(MAAdFormat *)format
                            andNotify:(id<MAAdViewAdapterDelegate>)delegate;
@end

@interface APRNativeAdDelegate : NSObject <APRNativeAdDelegate>
@property (nonatomic,  weak) AppierMediationAdapter *parentAdapter;
@property (nonatomic, strong) id<MANativeAdAdapterDelegate> delegate;
@property (nonatomic, strong) NSDictionary<NSString *, id> *serverParameters;
- (instancetype)initWithParentAdapter:(AppierMediationAdapter *)parentAdapter
                            andNotify:(id<MANativeAdAdapterDelegate>)delegate;
@end

@interface AppierMediationAdapter ()

@property (nonatomic, strong) APRInterstitialAd *aprInterstitialAd;
@property (nonatomic, strong) APRNativeAd *aprNativeAd;
@property (nonatomic, strong) APRBannerAd *aprBannerAd;
@property (nonatomic, strong) MAAppierNativeAd *maxNativeAd;

@property (nonatomic, strong) APRInterstitialAdDelegate *interstitialAdDelegate;
@property (nonatomic, strong) APRAdViewDelegate *adViewDelegate;
@property (nonatomic, strong) APRNativeAdDelegate *nativeAdViewDelegate;

@end

@implementation AppierMediationAdapter

static APRLogger *aprLogger;

#pragma mark - Class Initialization
+ (void)initialize{
    [super initialize];
    aprLogger = [[APRLogger alloc] initWithCategory:@"ALMediationAdapter"];
}

#pragma mark - MAdatper Methods

- (void)destroy {
    self.aprInterstitialAd.delegate = nil;
    self.aprInterstitialAd = nil;
    self.interstitialAdDelegate.delegate = nil;
    self.interstitialAdDelegate = nil;
    
    [self.maxNativeAd destroy];
    self.maxNativeAd = nil;
    self.aprNativeAd.delegate = nil;
    self.aprNativeAd = nil;
    self.nativeAdViewDelegate.delegate = nil;
    self.nativeAdViewDelegate = nil;
    
    self.aprBannerAd.delegate = nil;
    self.aprBannerAd = nil;
    self.adViewDelegate.delegate = nil;
    self.adViewDelegate = nil;
    
    aprLogger = nil;
}

- (NSString *)SDKVersion
{
    return [APRAds shared].version;
}

- (NSString *)adapterVersion
{
    return ADAPTER_VERSION;
}

- (void)initializeWithParameters:(id<MAAdapterInitializationParameters>)parameters completionHandler:(void (^)(MAAdapterInitializationStatus, NSString *_Nullable))completionHandler {
    [aprLogger debugLog:@"initializeWithParameters"];
    
    [[APRAds shared] startWithCompletion:^(BOOL success) {
        if(success){
            [aprLogger debugLog:@"APRAds SDK initialized successfully"];
        } else {
            // Ads load without the App Store ID and the SKAdNetwork IDs, so MAX must not take this
            // for a broken adapter.
            [aprLogger errorLog:@"APRAds SDK started, but fetching the App Store ID or the SKAdNetwork IDs failed"];
        }
        completionHandler(MAAdapterInitializationStatusInitializedSuccess, nil);
    }];
}

#pragma mark - MAInterstitialAdapter Methods

- (void)loadInterstitialAdForParameters:(nonnull id<MAAdapterResponseParameters>)parameters andNotify:(nonnull id<MAInterstitialAdapterDelegate>)delegate {
    NSString *placementId = parameters.thirdPartyAdPlacementIdentifier;
    NSString *adUnitId = parameters.adUnitIdentifier;
    [aprLogger debugLog:[NSString stringWithFormat:@"Load Interstitial Ad... placemendId = %@, adUnitId = %@", placementId, adUnitId]];
    
    APRAdUnitId *adUnitIdentifier = [[APRAdUnitId alloc] init:adUnitId];
    self.aprInterstitialAd = [[APRInterstitialAd alloc] initWithAdUnitId:(adUnitIdentifier)];
    
    APRAdExtras *extra = [[APRAdExtras alloc] init];
    [extra setWithKey:APRDataKeyAdUnitId value:adUnitId];
    [extra setWithKey:APRDataKeyZoneId value:placementId];
    
    self.interstitialAdDelegate = [[APRInterstitialAdDelegate alloc] initWithParentAdapter:self andNotify:delegate];
    self.aprInterstitialAd.delegate = self.interstitialAdDelegate;
    [self.aprInterstitialAd setWithExtras:extra];
    [self.aprInterstitialAd load];
}

- (void)showInterstitialAdForParameters:(nonnull id<MAAdapterResponseParameters>)parameters andNotify:(nonnull id<MAInterstitialAdapterDelegate>)delegate {
    NSString *placementId = parameters.thirdPartyAdPlacementIdentifier;
    NSString *adUnitId = parameters.adUnitIdentifier;
    [aprLogger debugLog:[NSString stringWithFormat:@"Show Interstitial Ad... placemendId = %@, adUnitId = %@", placementId, adUnitId]];
    if(self.aprInterstitialAd == nil){
        [aprLogger errorLog:@"aprInterstitialAd is nil"];
        [delegate didFailToDisplayInterstitialAdWithError: MAAdapterError.adDisplayFailedError];
        return;
    }
    UIViewController *presentingViewController = parameters.presentingViewController ?: [ALUtils topViewControllerFromKeyWindow];
    if(presentingViewController == nil){
        // show(from:) takes a non-null view controller.
        [aprLogger errorLog:@"No view controller to present the interstitial from"];
        [delegate didFailToDisplayInterstitialAdWithError: MAAdapterError.adDisplayFailedError];
        return;
    }
    [self.aprInterstitialAd showFrom:presentingViewController];
}

#pragma mark - MAAdViewAdapter Methods

- (void)loadAdViewAdForParameters:(nonnull id<MAAdapterResponseParameters>)parameters adFormat:(nonnull MAAdFormat *)adFormat andNotify:(nonnull id<MAAdViewAdapterDelegate>)delegate {
    NSString *placementId = parameters.thirdPartyAdPlacementIdentifier;
    NSString *adUnitId = parameters.adUnitIdentifier;
    [aprLogger debugLog:[NSString stringWithFormat:@"Load AdView Ad... placemendId = %@, adUnitId = %@", placementId, adUnitId]];
    
    APRAdUnitId *adUnitIdentifier = [[APRAdUnitId alloc] init:adUnitId];
    APRAdExtras *extra = [[APRAdExtras alloc] init];
    [extra setWithKey:APRDataKeyAdUnitId value:adUnitId];
    [extra setWithKey:APRDataKeyZoneId value:placementId];
    
    self.aprBannerAd = [[APRBannerAd alloc] initWithAdUnitId:(adUnitIdentifier)];
    self.adViewDelegate = [[APRAdViewDelegate alloc] initWithParentAdapter:self format:adFormat andNotify:delegate];
    self.aprBannerAd.delegate = self.adViewDelegate;
    [self.aprBannerAd setWithExtras:extra];
    [self.aprBannerAd load];
}

#pragma mark - MANativeAdAdapter Methods

- (void)loadNativeAdForParameters:(nonnull id<MAAdapterResponseParameters>)parameters andNotify:(nonnull id<MANativeAdAdapterDelegate>)delegate {
    NSString *placementId = parameters.thirdPartyAdPlacementIdentifier;
    NSString *adUnitId = parameters.adUnitIdentifier;
    [aprLogger debugLog:[NSString stringWithFormat:@"Load Native Ad... placemendId = %@, adUnitId = %@", placementId, adUnitId]];
    
    APRAdUnitId *adUnitIdentifier = [[APRAdUnitId alloc] init:adUnitId];
    APRAdExtras *extra = [[APRAdExtras alloc] init];
    [extra setWithKey:APRDataKeyAdUnitId value:adUnitId];
    [extra setWithKey:APRDataKeyZoneId value:placementId];
    
    self.aprNativeAd = [[APRNativeAd alloc] initWithAdUnitId:(adUnitIdentifier)];
    self.nativeAdViewDelegate = [[APRNativeAdDelegate alloc] initWithParentAdapter:self andNotify:delegate];
    self.aprNativeAd.delegate = self.nativeAdViewDelegate;
    [self.aprNativeAd setWithExtras:extra];
    dispatchOnMainQueue(^{
        [self.aprNativeAd loadAd];
    });
}

- (void)renderAPRNativeAd:(APRNativeAd *)nativeAd
                andNotify:(id<MANativeAdAdapterDelegate>)delegate
{
    if (!nativeAd)
    {
        [delegate didFailToLoadNativeAdWithError: MAAdapterError.noFill];
        return;
    }
    
    dispatchOnMainQueue(^{
        MAAppierNativeAd *maxNativeAd = [[MAAppierNativeAd alloc] initWithTracking:nativeAd delegate:delegate];
        self.maxNativeAd = maxNativeAd;
        [delegate didLoadAdForNativeAd: maxNativeAd withExtraInfo: nil];
    });
}

@end

@implementation APRInterstitialAdDelegate

#pragma mark - APRInterstitialAdDelegate

- (void)onInterstitialAdNoBid:(APRInterstitialAd *)interstitialAd {
    [aprLogger debugLog:@"onInterstitialAdNoBid"];
    [self.delegate didFailToLoadInterstitialAdWithError:MAAdapterError.noFill];
}

- (void)onInterstitialAdLoaded:(APRInterstitialAd *)interstitialAd {
    [aprLogger debugLog:@"onInterstitialAdLoaded"];
    [self.delegate didLoadInterstitialAd];
}

- (void)onInterstitialAdLoadedFailed:(APRInterstitialAd *)interstitialAd error:(APRError *)error {
    [aprLogger debugLog:[NSString stringWithFormat:@"onInterstitialAdLoadedFailed: %@", error.description]];
    [self.delegate didFailToLoadInterstitialAdWithError:APRMaxLoadError(error)];
}

- (void)onInterstitialAdShown:(APRInterstitialAd *)interstitialAd {
    [aprLogger debugLog:@"onInterstitialAdShown"];
    [self.delegate didDisplayInterstitialAd];
}

- (void)onInterstitialAdShownFailed:(APRInterstitialAd *)interstitialAd {
    [aprLogger debugLog:@"onInterstitialAdShownFailed"];
    [self.delegate didFailToDisplayInterstitialAdWithError:MAAdapterError.unspecified];
}

- (void)onInterstitialAdDismiss:(APRInterstitialAd *)interstitialAd {
    [aprLogger debugLog:@"onInterstitialAdDismiss"];
    [self.delegate didHideInterstitialAd];
}

- (void)onInterstitialAdClickedRecorded:(APRInterstitialAd *)interstitialAd {
    [aprLogger debugLog:@"onInterstitialAdClickedRecorded"];
    [self.delegate didClickInterstitialAd];
}

- (instancetype)initWithParentAdapter:(AppierMediationAdapter *)parentAdapter andNotify:(id<MAInterstitialAdapterDelegate>)delegate {
    self = [super init];
    if(self){
        self.parentAdapter = parentAdapter;
        self.delegate = delegate;
    }
    return self;
}

@end

@implementation APRAdViewDelegate

#pragma mark - APRAdViewDelegate

- (void)onBannerAdClickedRecorded:(APRBannerAd * _Nonnull)bannerAd {
    [aprLogger debugLog:@"onBannerAdClickedRecorded"];
    [self.delegate didClickAdViewAd];
}

- (void)onBannerAdClickedRecordedFailed:(APRBannerAd * _Nonnull)bannerAd error:(APRError * _Nonnull)error {
    [aprLogger debugLog:[NSString stringWithFormat:@"onBannerAdClickedRecordedFailed: %@", error.description]];
}

- (void)onBannerAdImpressionRecorded:(APRBannerAd * _Nonnull)bannerAd {
    [aprLogger debugLog:@"onBannerAdImpressionRecorded"];
    [self.delegate didDisplayAdViewAd];
}

- (void)onBannerAdImpressionRecordedFailed:(APRBannerAd * _Nonnull)bannerAd error:(APRError * _Nonnull)error {
    [aprLogger debugLog:[NSString stringWithFormat:@"onBannerAdImpressionRecordedFailed: %@", error.description]];
}

- (void)onBannerAdLoaded:(APRBannerAd * _Nonnull)bannerAd banner:(UIView * _Nonnull)banner {
    [aprLogger debugLog:@"onBannerAdLoaded"];
    [self.delegate didLoadAdForAdView:banner];
}

- (void)onBannerAdLoadedFailed:(APRBannerAd * _Nonnull)bannerAd error:(APRError * _Nonnull)error {
    [aprLogger debugLog:[NSString stringWithFormat:@"onBannerAdLoadedFailed: %@", error.description]];
    [self.delegate didFailToLoadAdViewAdWithError:APRMaxLoadError(error)];
}

- (void)onBannerAdNoBid:(APRBannerAd * _Nonnull)bannerAd {
    [aprLogger debugLog:@"onBannerAdNoBid"];
    [self.delegate didFailToLoadAdViewAdWithError:MAAdapterError.noFill];
}

- (instancetype)initWithParentAdapter:(AppierMediationAdapter *)parentAdapter format:(MAAdFormat *)format andNotify:(id<MAAdViewAdapterDelegate>)delegate {
    self = [super init];
    if(self){
        self.parentAdapter = parentAdapter;
        self.delegate = delegate;
    }
    return self;
}

@end

@implementation APRNativeAdDelegate

#pragma mark - APRNativeAdDelegate

- (void)onAdClickedRecorded:(APRNativeAd * _Nonnull)nativeAd {
    [aprLogger debugLog:@"onAdClickedRecorded"];
    [self.delegate didClickNativeAd];
}

- (void)onAdClickedRecordedFailed:(APRNativeAd * _Nonnull)nativeAd error:(APRError * _Nonnull)error {
    [aprLogger debugLog:[NSString stringWithFormat:@"onAdClickedRecordedFailed: %@", error.description]];
}

- (void)onAdImpressionRecorded:(APRNativeAd * _Nonnull)nativeAd {
    [aprLogger debugLog:@"onAdImpressionRecorded"];
}

- (void)onAdImpressionRecordedFailed:(APRNativeAd * _Nonnull)nativeAd error:(APRError * _Nonnull)error {
    [aprLogger debugLog:[NSString stringWithFormat:@"onAdImpressionRecordedFailed: %@", error.description]];
}

- (void)onAdLoaded:(APRNativeAd * _Nonnull)nativeAd {
    [aprLogger debugLog:@"onAdLoaded"];
    [self.parentAdapter renderAPRNativeAd:nativeAd andNotify:self.delegate];
}

- (void)onAdLoadedFailed:(APRNativeAd * _Nonnull)nativeAd error:(APRError * _Nonnull)error {
    [aprLogger debugLog:[NSString stringWithFormat:@"onAdLoadedFailed: %@", error.description]];
    [self.delegate didFailToLoadNativeAdWithError:APRMaxLoadError(error)];
}

- (void)onAdNoBid:(APRNativeAd * _Nonnull)nativeAd {
    [aprLogger debugLog:@"onAdNoBid"];
    [self.delegate didFailToLoadNativeAdWithError:MAAdapterError.noFill];
}

- (void)onAdShown:(APRNativeAd * _Nonnull)nativeAd {
    // On AppierAds 2.x this fires when the video view is built, before anyone sees the ad.
    // MAAppierNativeAd reports the display once the container is actually on screen.
    [aprLogger debugLog:@"onAdShown"];
}

- (instancetype)initWithParentAdapter:(AppierMediationAdapter *)parentAdapter andNotify:(id<MANativeAdAdapterDelegate>)delegate {
    self = [super init];
    if(self){
        self.parentAdapter = parentAdapter;
        self.delegate = delegate;
    }
    return self;
}

@end




