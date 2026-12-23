#import <UIKit/UIKit.h>
#import <CoreNFC/CoreNFC.h>
#import <QuartzCore/QuartzCore.h>
#import "TLRecord.h"

// All reader callbacks and UI transitions run on the main queue.
typedef enum { Idle, Reading, Ready, Sending, HandedOff, Problem, Unavailable, Failed } Stage;
static UIColor *ink(unsigned rgb) {
    return [UIColor colorWithRed:(rgb>>16)/255.0 green:((rgb>>8)&255)/255.0
                            blue:(rgb&255)/255.0 alpha:1];
}
static CGFloat smaller(CGFloat a,CGFloat b){return a<b?a:b;}
static UILabel *caption(CGFloat size, CGFloat weight, unsigned color, NSInteger lines) {
    UILabel *v=[UILabel new];
    v.font=[UIFont systemFontOfSize:size weight:weight]; v.textColor=ink(color);
    v.numberOfLines=lines; v.textAlignment=NSTextAlignmentCenter;
    v.adjustsFontSizeToFitWidth=YES; v.minimumScaleFactor=0.76;
    return v;
}
static UIButton *control(id target, SEL action, CGFloat size, unsigned color) {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitleColor:ink(color) forState:UIControlStateNormal];
    b.titleLabel.font=[UIFont systemFontOfSize:size weight:0.45];
    b.titleLabel.adjustsFontSizeToFitWidth=YES;
    b.titleLabel.minimumScaleFactor=0.8;
    [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

// Never execute schemes supplied by an NFC record. Only open HTTPS through iOS
// verified app associations. Reject normalization that changes the original URL.
static NSURL *checkedURL(NSString *raw, NSString *host) {
    NSURL *url=[NSURL URLWithString:raw];
    if(!url || ![url.absoluteString isEqualToString:raw] ||
       ![url.scheme.lowercaseString isEqualToString:@"https"] ||
       ![url.host.lowercaseString isEqualToString:host] ||
       url.user || url.password || url.port) return nil;
    return url;
}

// On a recognized sticker only, offer the HTTPS QR already contained in the tag
// if the original Universal Link was rejected. Do not synthesize a payment URL.
static NSString *valueFor(NSURLComponents *parts, NSString *key) {
    NSString *answer=nil;
    for(NSURLQueryItem *item in parts.queryItems) {
        if([item.name isEqualToString:key]) {
            if(answer || !item.value.length) return nil;
            answer=item.value;
        }
    }
    return answer;
}
static NSURL *stickerAlternative(NSURL *original) {
    if(![original.host.lowercaseString isEqualToString:@"render.alipay.com"] ||
       ![original.path isEqualToString:@"/p/s/ulink/sn"]) return nil;
    NSURLComponents *outer=[NSURLComponents componentsWithURL:original resolvingAgainstBaseURL:NO];
    NSString *embedded=valueFor(outer,@"scheme");
    if(!embedded.length) return nil;
    NSURLComponents *inner=[NSURLComponents componentsWithString:embedded];
    if(![inner.scheme.lowercaseString isEqualToString:@"alipay"] ||
       ![inner.host isEqualToString:@"nfc"] || ![inner.path isEqualToString:@"/app"] ||
       inner.user || inner.password || inner.port || inner.fragment ||
       ![valueFor(inner,@"id") isEqualToString:@"10000007"] ||
       ![valueFor(inner,@"actionType") isEqualToString:@"route"]) return nil;
    NSString *raw=valueFor(inner,@"codeContent");
    if(!raw.length || raw.length>TL_MAX) return nil;
    NSData *bytes=[raw dataUsingEncoding:NSUTF8StringEncoding];
    TLReading r={0};
    TLAdd(&r,3,bytes.bytes,bytes.length,NULL,0);
    NSURL *alt=nil;
    if(r.result==TLFound && [raw hasPrefix:@"https://qr.alipay.com/"])
        alt=checkedURL(raw,@"qr.alipay.com");
    TLClear(&r);
    return alt;
}

@interface TapController : UIViewController <NFCNDEFReaderSessionDelegate>
@property(nonatomic,strong) NFCNDEFReaderSession *session;
@property(nonatomic,strong) NSURL *pending;
@property(nonatomic,strong) NSURL *alternative;
@property(nonatomic,strong) NSDate *deadline;
@property(nonatomic,strong) UIImageView *mark,*illustration;
@property(nonatomic,strong) UILabel *brand,*statusLine,*heading,*detail,*footer;
@property(nonatomic,strong) UIButton *mainButton,*secondary,*help;
@property(nonatomic) Stage stage;
@property(nonatomic) BOOL hasStarted;
@property(nonatomic) NSUInteger generation;
- (void)autoStart;
- (void)background;
- (void)resume;
@end

@implementation TapController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=ink(0xf5f8fd);
    self.mark=[[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Icon60"]];
    self.mark.layer.cornerRadius=8; self.mark.clipsToBounds=YES;
    self.brand=caption(20,0.54,0x112746,1);
    self.brand.textAlignment=NSTextAlignmentLeft; self.brand.text=@"轻触 NFC";
    self.help=control(self,@selector(instructions),15,0x2357c8);
    [self.help setTitle:@"使用说明" forState:UIControlStateNormal];
    self.illustration=[[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Touch"]];
    self.illustration.contentMode=UIViewContentModeScaleAspectFit;
    self.statusLine=caption(14,0.40,0x225bcf,1);
    self.statusLine.backgroundColor=ink(0xe3edff);
    self.statusLine.layer.cornerRadius=15;
    self.statusLine.clipsToBounds=YES;
    self.heading=caption(27,0.52,0x10264a,1);
    self.detail=caption(16,0.0,0x516783,3);
    self.mainButton=control(self,@selector(primary),18,0xffffff);
    self.mainButton.layer.cornerRadius=17;
    self.secondary=control(self,@selector(retry),16,0x2458bd);
    self.footer=caption(13,0.0,0x576e8b,2);
    for(UIView *v in @[self.mark,self.brand,self.help,self.illustration,self.statusLine,self.heading,
                       self.detail,self.mainButton,self.secondary,self.footer]) [self.view addSubview:v];
    [self render:Idle badge:@"NFC 读卡" title:@"准备感应" body:@"把 iPhone 顶部靠近收款贴纸\n或收银机的感应区。"];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds=self.view.bounds; UIEdgeInsets safe=self.view.safeAreaInsets;
    CGFloat w=bounds.size.width, top=safe.top, h=bounds.size.height-top-safe.bottom;
    CGFloat pad=w<360?18:24, area=smaller(w-2*pad,410), x=(w-area)*0.5;
    CGFloat bY=top+h-(h<590?133:149), head=top+(h<590?8:14);
    self.mark.frame=CGRectMake(x,head+5,34,34);
    self.brand.frame=CGRectMake(x+44,head,area-136,44);
    self.help.frame=CGRectMake(x+area-76,head,82,44);
    CGFloat heroY=head+51, band=smaller(300,bY-heroY-164);
    if(band<50)band=50;
    CGFloat air=(bY-heroY-164-band)*0.42;
    if(air<0)air=0;
    self.illustration.frame=CGRectMake(0,heroY+air,w,band);
    CGFloat sy=heroY+air+band+9, pill=smaller(area,smaller(290,42+9.0*self.statusLine.text.length));
    if(pill<110)pill=110;
    self.statusLine.frame=CGRectMake((w-pill)*0.5,sy,pill,30);
    self.heading.frame=CGRectMake(x-5,sy+39,area+10,37);
    self.detail.frame=CGRectMake(x-4,sy+79,area+8,67);
    self.mainButton.frame=CGRectMake(x,bY,area,54);
    self.secondary.frame=CGRectMake(x,bY+55,area,44);
    self.footer.frame=CGRectMake(10,bY+(h<590?97:102),w-20,34);
}
- (void)render:(Stage)stage badge:(NSString *)badge title:(NSString *)title body:(NSString *)message {
    self.stage=stage;
    self.statusLine.text=badge;
    self.heading.text=title; self.detail.text=message;
    BOOL issue=stage==Problem || stage==Unavailable || stage==Failed;
    self.statusLine.textColor=ink(issue?0x964510:(stage==Ready?0x036456:0x1556c6));
    self.statusLine.backgroundColor=ink(issue?0xffecd8:(stage==Ready?0xd3f7ed:0xe5eeff));
    NSString *button=@"开始感应";
    switch(stage){
        case Reading: button=@"正在感应…"; break;
        case Ready: button=@"打开支付宝"; break;
        case Sending: button=@"正在打开…"; break;
        case Failed: button=@"打开支付宝扫一扫"; break;
        case Unavailable: button=@"重新检查"; break;
        case Problem: case HandedOff: button=@"重新感应"; break;
        default: break;
    }
    [self.mainButton setTitle:button forState:UIControlStateNormal];
    self.mainButton.enabled=stage!=Reading && stage!=Sending;
    self.mainButton.backgroundColor=ink(self.mainButton.enabled?0x1557e8:0x869dbf);
    BOOL again=stage==Ready || stage==Failed;
    self.secondary.hidden=stage==Reading || stage==Sending;
    [self.secondary setTitle:again?@"重新感应":@"打开支付宝扫一扫" forState:UIControlStateNormal];
    self.footer.text=stage==Ready?@"请先确认商家和金额，打开链接可能直接付款。":@"只在本机读卡，不保存收款链接。";
    self.help.enabled=stage!=Reading && stage!=Sending;
    [self.view setNeedsLayout];
}
- (void)instructions {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"如何使用轻触"
        message:@"贴纸收款\n出现系统读卡框后，将手机顶部贴近标志。读到后移开手机。\n\n电子收银机\n先等店员输入金额，再靠近感应区。每笔重新感应一次。\n\n确认商家及金额后再打开支付宝，实际结果请看支付宝账单。若收银机不提供可读取的链接，请改用扫码。\n\n轻触是独立读卡工具，无法查询支付结果。"
        preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)forget {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(expire) object:nil];
    self.pending=nil; self.alternative=nil; self.deadline=nil;
}
- (void)expire {
    if(self.stage!=Ready)return;
    [self forget];
    [self render:Problem badge:@"已清除" title:@"请重新感应" body:@"上次读取已超过 30 秒。\n请确认订单仍然有效。"];
}
- (void)autoStart {
    if(self.hasStarted || !self.view.window || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    self.hasStarted=YES;
    [self scan];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self autoStart];
}
- (void)resume {
    if(!self.hasStarted) [self autoStart];
    if(self.stage==Ready && self.deadline.timeIntervalSinceNow<=0) [self expire];
}
- (void)background {
    self.generation++;
    NFCNDEFReaderSession *s=self.session;
    self.session=nil;
    [s invalidateSession];
    [self forget];
    if(self.stage==Sending || self.stage==HandedOff){
        [self render:HandedOff badge:@"已离开轻触" title:@"请核对支付结果" body:@"在支付宝账单中确认交易状态。\n同一笔订单请勿重复付款。"];
    } else {
        [self render:Idle badge:@"NFC 读卡" title:@"准备感应" body:@"已清除上次读取的内容。\n新订单请重新感应。"];
    }
}
- (void)scan {
    if(self.session || self.stage==Sending)return;
    self.hasStarted=YES; self.generation++;
    [self forget];
    if(![NFCNDEFReaderSession readingAvailable]) {
        [self render:Unavailable badge:@"NFC 不可用" title:@"无法启动读卡" body:@"请检查机型和 App 的 NFC 签名权限。\n也可以用支付宝扫一扫。"];
        return;
    }
    [self render:Reading badge:@"等待标签" title:@"靠近感应区" body:@"贴纸可以直接感应。\n电子收银机请先等店员输入金额。"];
    self.session=[[NFCNDEFReaderSession alloc] initWithDelegate:self queue:dispatch_get_main_queue()
                                      invalidateAfterFirstRead:YES];
    if(!self.session) {
        [self render:Unavailable badge:@"NFC 不可用" title:@"未能创建读卡会话" body:@"请检查 App 是否具备 NFC 读卡权限。"];
        return;
    }
    self.session.alertMessage=@"将 iPhone 顶部靠近收款贴纸或已就绪的收银机，读到后移开。";
    [self.session beginSession];
}
- (void)readerSession:(NFCNDEFReaderSession *)session didDetectNDEFs:(NSArray<NFCNDEFMessage *> *)messages {
    if(session!=self.session || self.stage!=Reading)return;
    TLReading reading={0};
    for(NFCNDEFMessage *m in messages) {
        for(NFCNDEFPayload *p in m.records) {
            NSData *t=p.type, *v=p.payload;
            TLAdd(&reading,(unsigned)p.typeNameFormat,t.bytes,t.length,v.bytes,v.length);
        }
    }
    NSString *host=[NSString stringWithUTF8String:reading.host];
    if(reading.result==TLFound){
        self.pending=checkedURL([NSString stringWithUTF8String:reading.url],host);
    }
    TLResult result=reading.result;
    TLClear(&reading);
    if(self.pending) {
        self.deadline=[NSDate dateWithTimeIntervalSinceNow:30.0];
        self.alternative=stickerAlternative(self.pending);
        [self render:Ready badge:host title:@"已读到支付宝链接" body:@"请移开手机，确认收款方和金额。\n链接将在 30 秒后从本机清除。"];
        [self performSelector:@selector(expire) withObject:nil afterDelay:30.0];
    } else if(result==TLOtherSite) {
        [self render:Problem badge:host title:@"暂不支持这个域名" body:@"只接收支付宝域名下的 HTTPS 链接。\n没有打开任何网页。"];
    } else if(result==TLAmbiguous) {
        [self render:Problem badge:@"多个链接" title:@"请只靠近一个标签" body:@"读到了不同的网址，为避免选错收款方，\n本次没有打开链接。"];
    } else {
        [self render:Problem badge:@"没有可用链接" title:@"换个位置再试" body:@"请对准收款贴纸或已就绪的收银机。\n只支持可读取的 NDEF 网址。"];
    }
}
- (void)readerSession:(NFCNDEFReaderSession *)session didInvalidateWithError:(NSError *)error {
    if(session!=self.session)return;
    self.session=nil;
    if(self.stage!=Reading)return; // successful one-shot sessions also invalidate
    if(error.code==200){
        [self render:Idle badge:@"已取消" title:@"准备感应" body:@"把 iPhone 顶部靠近收款贴纸\n或收银机的感应区。"];
    } else if(error.code==201){
        [self render:Problem badge:@"等待超时" title:@"未读到标签" body:@"请检查收银机是否已就绪，\n然后再试一次。"];
    } else if(error.code==203){
        [self render:Problem badge:@"读卡器忙" title:@"稍后再试" body:@"请先结束其他 NFC 或钱包操作。"];
    } else {
        NSString *reason=[NSString stringWithFormat:@"NFC · %ld",(long)error.code];
        [self render:Problem badge:reason title:@"读卡未完成" body:@"请检查 NFC 权限并重新感应。\n若仍失败，请改用支付宝扫码。"];
    }
}
- (void)primary {
    if(self.stage==Ready)[self openVerifiedLink];
    else if(self.stage==Failed)[self scanner];
    else [self scan];
}
- (void)retry {
    if(self.stage==Ready || self.stage==Failed)[self scan];
    else [self scanner];
}
- (void)scanner {
    // Fixed scanner shortcut. Never append tag content to a custom URL scheme.
    [self forget];
    NSUInteger token=++self.generation;
    [self render:Sending badge:@"扫一扫" title:@"正在打开支付宝" body:@"请使用商家提供的收款码。"];
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"alipays://platformapi/startapp?appId=10000007"]
        options:[NSDictionary dictionary] completionHandler:^(BOOL ok) {
        if(self.generation!=token)return;
        [self render:ok?HandedOff:Problem badge:@"扫一扫" title:ok?@"已请求打开扫一扫":@"无法打开支付宝"
          body:ok?@"请在支付宝内核对收款信息。":@"请确认已安装支付宝，或手动打开扫一扫。"];
    }];
}
- (void)openVerifiedLink {
    if(!self.pending || self.deadline.timeIntervalSinceNow<=0) { [self expire];return; }
    NSURL *selected=self.pending;
    self.pending=nil;
    NSUInteger token=++self.generation;
    [self render:Sending badge:@"通用链接" title:@"正在打开支付宝" body:@"请在支付宝中核对交易结果。"];
    [UIApplication.sharedApplication openURL:selected options:@{UIApplicationOpenURLOptionUniversalLinksOnly:@YES}
        completionHandler:^(BOOL success) {
        if(self.generation!=token)return;
        if(success){
            [self forget];
            [self render:HandedOff badge:@"已交给系统" title:@"请核对支付结果" body:@"跳转不代表支付成功。\n请以支付宝账单为准。"];
        } else if(self.alternative && self.deadline.timeIntervalSinceNow>0){
            self.pending=self.alternative;
            self.alternative=nil;
            [self render:Ready badge:@"qr.alipay.com" title:@"可尝试贴纸内的收款码"
              body:@"原链接未能打开。确认仍需付款后，\n可尝试打开同一贴纸内的二维码链接。"];
        } else {
            [self forget];
            [self render:Failed badge:@"链接未被接收" title:@"没有 App 接收链接" body:@"此版本可能不支持这个通用链接。\n请改用支付宝扫一扫或付款码。"];
        }
    }];
}
@end

@interface TapApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) TapController *screen;
@end
@implementation TapApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    self.screen=[TapController new];
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController=self.screen;
    [self.window makeKeyAndVisible];
    return YES;
}
- (void)applicationDidBecomeActive:(UIApplication *)application { [self.screen resume]; }
- (void)applicationDidEnterBackground:(UIApplication *)application { [self.screen background]; }
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass([TapApp class])); }
}
