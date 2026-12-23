# Alipay-NFC-reader

独立的 iPhone 前台读卡工具。测试机型为 iPhone SE2，最低系统为 iOS 14.0。应用只读取标签内容，由 iOS 和接收链接的 App 处理后续操作。

## How-to-use

打开轻触，等系统读卡窗口出现后再接触设备。首次启动会自动感应。取消、返回或需要读取下一笔时，点「开始感应」或「重新感应」。

- **收款贴纸**　把手机顶部靠近贴纸的 NFC 感应区。若贴纸带有安卓或其他系统的应用标识，轻触会跳过这些记录。
- **电子收银机**　先等收银员确认订单、终端进入收款状态，再把手机顶部靠近感应区。每笔重新读取。轻触不会复用上一笔数据，也不会重写订单参数。

读到链接后立即移开手机。先在商户处确认收款方和金额，再点「打开支付宝」。**部分支付设置可能在打开链接时直接扣款。** 轻触无法确认收款人身份、交易金额或扣款结果。同一订单如果已经尝试跳转，先查支付宝账单和收银机结果，再决定是否需要重新操作。

## 支持范围

1. 通过公开的 Core NFC 接口读取 NDEF 标签。支持标准 URI、绝对 URI、含单个 HTTPS 网址的 UTF-8 文本和一层 Smart Poster。忽略其他平台的应用标识。多个不同 URI 会被拒绝。
2. 只接受主机名为 alipay.com 或其真实子域名的 HTTPS 网址。拒绝网址中的用户信息、端口、错误转义、控制字符等。界面只显示域名。不会执行标签提供的自定义 URL Scheme。
3. 通过 iOS 的 Universal Links 将原链接交给设备上的关联 App。没有网页回退。能否打开取决于这台机器上支付宝的版本、关联域名、具体路径和订单状态。打开成功也不代表交易完成。
4. 仅当原链接无法打开、且识别出一种特定的收款贴纸格式时，才会另行提示尝试标签内已有的 qr.alipay.com 链接。需再次手动确认。工具不会生成新的收款码。
5. 「打开支付宝扫一扫」只请求打开扫码器，不传入 NFC 内容，不能让没有二维码的终端变成扫码收款。
6. 读取的链接仅保留在内存中，30 秒后、重新感应或切入后台时清除。30 秒是工具的保留期限，商户订单可能更早过期。应用不写 NFC 标签，不访问剪贴板，不保存收款网址，不向服务器提交标签或调用支付接口。

## 常见情况

| 看到的提示 | 可以怎么做 |
| --- | --- |
| NFC 不可用或读卡未完成 | 确认设备支持 NFC 读卡，签名具备相应读卡权限。关闭其他读卡或钱包操作，重新打开轻触。 |
| 等待超时 | 让收银员确认订单已就绪，再将手机顶部靠近设备。有些终端不提供可供第三方应用读取的 NDEF 记录。 |
| 暂不支持这个域名 | 只需记录显示的域名和设备类型。不要发送完整网址、付款码、订单号或交易参数。 |
| 没有可用链接 | 可能是非标准标签、受限协议或不受支持的网址。请改用商户支持的支付方式。 |
| 没有 App 接收链接 | 已完成读卡，但 iOS 没有将此网址交给关联 App。确认已安装官方支付宝。不要为了测试而卸载旧版。 |
| 打开后仍提示升级或只到首页 | 可能还需要特定的系统调用信息或新版客户端。工具无法替代支付宝的兼容性判断。 |

## 安装与源码

随附 IPA 是 Windows 上用 Clang 和 Zig 交叉编译的 ARM64 本地测试构建，使用公开接口的精简声明和链接桩。签名仅为本地 ad hoc 签名，不含 Apple 开发者证书或描述文件，无法保证在普通 iPhone 上直接安装。包内声明了 NFC 读取能力。实际是否获准使用由设备和签名环境决定。

若使用正常开发签名，可用支持目标系统的 Xcode 打开 TapLink.xcodeproj，选中 TapLink 目标并设置自己的开发团队、唯一 Bundle Identifier 和支持 NFC 的描述文件。确认「Signing & Capabilities」中启用了 Near Field Communication Tag Reading。选择实体 iPhone 编译运行。该工程使用苹果 SDK 自带的正式头文件，无需其他代码依赖。工程针对旧版系统保留 NDEF 与 TAG 两项，若在较新 SDK 上验证时明确提示 NDEF 被禁用，按当前苹果文档检查能力配置。

- TapLink/main.m 包含界面、前台读卡、限时清除和用户确认后的跳转。
- TapLink/TLRecord.c 和 TLRecord.h 包含可独立测试的 NDEF 记录解析和 URL 校验。
- Tests/records.c 使用虚构数据测试解析器，不发起网络访问。可在工程根目录用下方命令复验。
- Preview.png 是按 SE 2 尺寸绘制的界面示意，实际读卡时会叠加苹果的系统窗口。

```sh
cc -std=c11 -Wall -Wextra Tests/records.c TapLink/TLRecord.c -o records
./records
```

已检查 ARM64 程序结构、资源、权限声明和模拟输入。没有在 SE 2 的 iOS 14.3 上安装运行，未用真实贴纸、电子收银机或真实付款验证。第一次试用建议只读到域名就退出，不要为了测试发起交易。

可参考苹果的 [Core NFC 读卡示例](https://developer.apple.com/documentation/corenfc/building-an-nfc-tag-reader-app)、[NFC 能力说明](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.nfc.readersession.formats)、[通用链接限制](https://developer.apple.com/documentation/uikit/uiapplication/openexternalurloptionskey/universallinksonly)和[关联域名说明](https://developer.apple.com/documentation/xcode/supporting-associated-domains)。部分贴纸格式依据[公开样例](https://xiaohei.moe/post/2024/11/25/alipay-nfc-tag/)，实际终端可能不同。
