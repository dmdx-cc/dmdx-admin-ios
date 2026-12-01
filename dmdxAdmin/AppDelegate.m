#import "AppDelegate.h"
#import <WebKit/WebKit.h>
#import "Config.h"

// KVO context
static void *kJBBrowserKVOContext = &kJBBrowserKVOContext;

#pragma mark - JBBrowserViewController

@interface JBBrowserViewController : UIViewController <WKNavigationDelegate, WKUIDelegate>

@property (nonatomic, copy) NSString *pageURL;
@property (nonatomic, copy) NSString *tabTitle;
@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UIView *errorView;
@property (nonatomic, strong) UILabel *errorLabel;
@property (nonatomic, strong) UIButton *retryButton;
@property (nonatomic, strong) WKProcessPool *processPool;
@property (nonatomic, assign) BOOL didLoadOnce;

- (instancetype)initWithURL:(NSString *)url title:(NSString *)title processPool:(WKProcessPool *)pool;

@end

@implementation JBBrowserViewController

- (instancetype)initWithURL:(NSString *)url title:(NSString *)title processPool:(WKProcessPool *)pool {
    self = [super init];
    if (self) {
        self.pageURL = url;
        self.tabTitle = title;
        self.processPool = pool;
        self.didLoadOnce = NO;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.title = self.tabTitle;

    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.processPool = self.processPool;
    config.allowsInlineMediaPlayback = YES;
    if (@available(iOS 10.0, *)) {
        config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    }

    self.webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:config];
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    self.webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.webView.allowsBackForwardNavigationGestures = YES;
    if (@available(iOS 13.0, *)) {
        self.webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;
    }
    [self.view addSubview:self.webView];

    UILayoutGuide *guide = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.webView.topAnchor constraintEqualToAnchor:guide.topAnchor],
        [self.webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor]
    ]];

    // 下拉刷新
    UIRefreshControl *refresh = [[UIRefreshControl alloc] init];
    [refresh addTarget:self action:@selector(pullRefresh:) forControlEvents:UIControlEventValueChanged];
    if (@available(iOS 10.0, *)) {
        self.webView.scrollView.refreshControl = refresh;
    }

    // 顶部进度条
    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressView.progressTintColor = [UIColor systemBlueColor];
    self.progressView.trackTintColor = [UIColor clearColor];
    [self.view addSubview:self.progressView];
    [NSLayoutConstraint activateConstraints:@[
        [self.progressView.topAnchor constraintEqualToAnchor:guide.topAnchor],
        [self.progressView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.progressView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.progressView.heightAnchor constraintEqualToConstant:2.0]
    ]];

    // 错误占位层
    self.errorView = [[UIView alloc] init];
    self.errorView.translatesAutoresizingMaskIntoConstraints = NO;
    self.errorView.hidden = YES;
    self.errorView.backgroundColor = [UIColor systemBackgroundColor];
    [self.view addSubview:self.errorView];
    [NSLayoutConstraint activateConstraints:@[
        [self.errorView.topAnchor constraintEqualToAnchor:guide.topAnchor],
        [self.errorView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.errorView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.errorView.bottomAnchor constraintEqualToAnchor:guide.bottomAnchor]
    ]];

    self.errorLabel = [[UILabel alloc] init];
    self.errorLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.errorLabel.text = @"无法连接，请检查网络后重试";
    self.errorLabel.textColor = [UIColor secondaryLabelColor];
    self.errorLabel.font = [UIFont systemFontOfSize:15];
    self.errorLabel.textAlignment = NSTextAlignmentCenter;
    self.errorLabel.numberOfLines = 0;
    [self.errorView addSubview:self.errorLabel];

    self.retryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.retryButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.retryButton setTitle:@"重试" forState:UIControlStateNormal];
    [self.retryButton addTarget:self action:@selector(retryLoad) forControlEvents:UIControlEventTouchUpInside];
    [self.errorView addSubview:self.retryButton];

    [NSLayoutConstraint activateConstraints:@[
        [self.errorLabel.centerXAnchor constraintEqualToAnchor:self.errorView.centerXAnchor],
        [self.errorLabel.centerYAnchor constraintEqualToAnchor:self.errorView.centerYAnchor constant:-30],
        [self.errorLabel.leadingAnchor constraintEqualToAnchor:self.errorView.leadingAnchor constant:32],
        [self.errorLabel.trailingAnchor constraintEqualToAnchor:self.errorView.trailingAnchor constant:-32],
        [self.retryButton.topAnchor constraintEqualToAnchor:self.errorLabel.bottomAnchor constant:20],
        [self.retryButton.centerXAnchor constraintEqualToAnchor:self.errorView.centerXAnchor]
    ]];

    // KVO
    [self.webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:kJBBrowserKVOContext];

    // 导航栏按钮：刷新 / 回首页
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reloadPage)],
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"house"] style:UIBarButtonItemStylePlain target:self action:@selector(goHome)]
    ];

    [self loadPage];
}

- (void)dealloc {
    @try {
        [_webView removeObserver:self forKeyPath:@"estimatedProgress" context:kJBBrowserKVOContext];
    } @catch (__unused NSException *e) {}
}

- (void)loadPage {
    NSURL *url = [NSURL URLWithString:self.pageURL];
    if (!url) return;
    NSURLRequest *req = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:30];
    [self.webView loadRequest:req];
}

- (void)reloadPage {
    [self.webView reload];
}

- (void)goHome {
    [self.webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:self.pageURL]]];
}

- (void)retryLoad {
    self.errorView.hidden = YES;
    [self loadPage];
}

- (void)pullRefresh:(UIRefreshControl *)sender {
    [self.webView reload];
}

#pragma mark KVO

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == kJBBrowserKVOContext && [keyPath isEqualToString:@"estimatedProgress"]) {
        float p = self.webView.estimatedProgress;
        [self.progressView setProgress:p animated:YES];
        self.progressView.hidden = (p >= 1.0);
        if (p >= 1.0) {
            self.progressView.progress = 0;
            [self.webView.scrollView.refreshControl endRefreshing];
        }
    } else {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    }
}

#pragma mark WKNavigationDelegate

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    self.didLoadOnce = YES;
    self.errorView.hidden = YES;
    [self.webView.scrollView.refreshControl endRefreshing];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code == NSURLErrorCancelled) return;
    self.errorLabel.text = [NSString stringWithFormat:@"无法连接：%@", error.localizedDescription];
    self.errorView.hidden = NO;
    [self.webView.scrollView.refreshControl endRefreshing];
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code == NSURLErrorCancelled) return;
    self.errorLabel.text = [NSString stringWithFormat:@"加载失败：%@", error.localizedDescription];
    if (!self.didLoadOnce) self.errorView.hidden = NO;
    [self.webView.scrollView.refreshControl endRefreshing];
}

// target=_blank 在当前 WebView 打开，避免点了没反应
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)navigationAction windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (!navigationAction.targetFrame.isMainFrame) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

#pragma mark WKUIDelegate - 弹窗改为原生 Alert

- (void)webView:(WKWebView *)webView runJavaScriptAlertPanelWithMessage:(NSString *)message initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))completionHandler {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"提示" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好的" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) { completionHandler(); }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)webView:(WKWebView *)webView runJavaScriptConfirmPanelWithMessage:(NSString *)message initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))completionHandler {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"确认" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction * _Nonnull action) { completionHandler(NO); }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) { completionHandler(YES); }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

#pragma mark - AppDelegate

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    WKProcessPool *sharedPool = [[WKProcessPool alloc] init]; // 三页共享 Cookie / 登录态

    JBBrowserViewController *front = [[JBBrowserViewController alloc] initWithURL:kFrontURL title:@"前台" processPool:sharedPool];
    JBBrowserViewController *admin = [[JBBrowserViewController alloc] initWithURL:kAdminURL title:@"后台" processPool:sharedPool];
    JBBrowserViewController *support = [[JBBrowserViewController alloc] initWithURL:kSupportURL title:@"客服" processPool:sharedPool];

    UINavigationController *navFront = [[UINavigationController alloc] initWithRootViewController:front];
    UINavigationController *navAdmin = [[UINavigationController alloc] initWithRootViewController:admin];
    UINavigationController *navSupport = [[UINavigationController alloc] initWithRootViewController:support];

    UITabBarController *tab = [[UITabBarController alloc] init];
    tab.viewControllers = @[navFront, navAdmin, navSupport];

    front.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"前台" image:[UIImage systemImageNamed:@"house"] tag:0];
    admin.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"后台" image:[UIImage systemImageNamed:@"gearshape"] tag:1];
    support.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"客服" image:[UIImage systemImageNamed:@"bubble.left.and.bubble.right"] tag:2];

    if (@available(iOS 13.0, *)) {
        tab.tabBar.tintColor = [UIColor systemBlueColor];
    }

    self.window.rootViewController = tab;
    [self.window makeKeyAndVisible];
    return YES;
}

@end
