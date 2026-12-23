# Alipay NFC Reader for iOS

On iOS 14, using Alipay’s tap-to-pay feature can bring up an App Clip that asks you to upgrade iOS. TapLink (轻触) skips the App Clip and passes the merchant’s link directly to Alipay.

TapLink is a standalone iPhone app that reads NFC tags while it’s in the foreground. It requires iOS 14.0 or later. The reference device for testing is the iPhone SE (2nd generation). TapLink only reads the tag. iOS and the app that opens the link handle everything that follows.

## How to use TapLink

Open TapLink and wait for the iOS NFC prompt before bringing your iPhone near the sticker or terminal. Scanning starts automatically on first launch. If you cancel, return to TapLink, or need to scan for another transaction, tap **Start Scanning** or **Scan Again**.

- **NFC payment stickers** — Hold the top of your iPhone near the sticker’s NFC symbol. TapLink skips records that identify apps on Android or other platforms.
- **Electronic payment terminals** — Wait for the cashier to confirm the order and for the terminal to be ready for payment. Then hold the top of your iPhone near the contactless reader. Scan again for each transaction. TapLink never reuses data from a previous transaction or changes the order parameters.

Once TapLink reads the link, you can move your phone away. Confirm the recipient and amount with the merchant before tapping **Open Alipay**.

> **Warning — Depending on your payment settings, opening the link may charge you immediately.**

TapLink cannot verify the recipient’s identity, the transaction amount, or whether you were charged. If you’ve already tried to open the link for this order, check your Alipay transaction history and the result on the merchant’s terminal before trying again.

## Supported formats and behavior

1. TapLink reads NDEF tags through Apple’s public Core NFC API. It supports standard URI records, absolute URI records, UTF-8 text records containing a single HTTPS URL, and one level of Smart Poster nesting. It ignores app identifiers for other platforms and rejects tags containing multiple distinct URIs.
2. TapLink accepts only HTTPS URLs whose hostname is `alipay.com` or a subdomain of `alipay.com`. It rejects URLs containing user information, explicit ports, malformed escape sequences, or control characters. It displays only the domain name and never opens custom URL schemes supplied by a tag.
3. TapLink uses iOS Universal Links to pass the original URL to the associated app on your device. There’s no browser fallback. Whether the link opens depends on the installed version of Alipay, its associated domains, the URL path, and the order status. **Opening a link does not confirm payment.**
4. If the original link fails to open and TapLink recognizes a specific payment sticker format, it offers to open the `qr.alipay.com` link already on the sticker. You must confirm this separately. TapLink never generates a new payment QR code.
5. **Open Alipay Scanner** only launches Alipay’s QR code scanner. It passes no NFC data to the scanner. This option works only if the merchant provides a QR code to scan.
6. TapLink keeps the link in memory only. It clears the link after 30 seconds, when you scan again, or when the app enters the background, whichever comes first. The merchant’s order may expire sooner. TapLink never writes to NFC tags, accesses the clipboard, saves payment URLs, sends tag data to a server, or calls payment APIs.

## Troubleshooting

| Message or symptom | What to do |
| --- | --- |
| NFC unavailable or scan incomplete | Check that your iPhone supports NFC tag reading and that the app was signed with the required NFC entitlement. End any other NFC or Wallet activity, then reopen TapLink. |
| Scan timed out | Ask the cashier to confirm the order is ready, then hold the top of your iPhone near the reader. Some terminals don’t provide NDEF records that third-party apps can read. |
| Unsupported domain | Note only the displayed domain and the type of device you scanned. Never share the full URL, payment code, order number, or transaction parameters. |
| No usable link | The tag may use a nonstandard format, a restricted protocol, or an unsupported URL. Use another payment method the merchant accepts. |
| No app could open the link | TapLink read the tag, but iOS couldn’t pass the URL to an associated app. Check that the official Alipay app is installed. Don’t uninstall an older version just to test this. |
| Alipay still asks you to upgrade or opens only its home screen | Alipay may require additional information from iOS when it opens, or you may need a newer version of Alipay. TapLink cannot override Alipay’s compatibility checks. |

## Installation and source code

The included IPA is an ARM64 test build cross-compiled on Windows with Clang and Zig. It uses minimal declarations for public APIs and linker stubs. It has a local ad hoc signature and includes no Apple developer certificate or provisioning profile. Direct installation on a standard iPhone may fail. The build declares the NFC tag-reading entitlement, but actual access depends on the device and signing configuration.

To build with Apple development signing, open `TapLink.xcodeproj` in a version of Xcode that supports your target iOS version. Select the **TapLink** target and configure your development team, a unique bundle identifier, and a provisioning profile that supports NFC. Under **Signing & Capabilities**, enable **Near Field Communication Tag Reading**. Select a physical iPhone, then build and run the app.

The Xcode project uses the official headers from Apple’s SDK and has no third-party code dependencies. It includes both `NDEF` and `TAG` for compatibility with older versions of iOS. If a newer SDK reports during validation that `NDEF` is disallowed, check the capability settings against Apple’s current documentation.

- `TapLink/main.m` handles the interface, foreground NFC scanning, automatic link expiration, and opening links after you confirm.
- `TapLink/TLRecord.c` and `TapLink/TLRecord.h` implement NDEF record parsing and URL validation. You can test them independently of the iPhone app.
- `Tests/records.c` tests the parser with synthetic data and makes no network requests.
- `Preview.png` shows the interface at the dimensions of an iPhone SE (2nd generation). During a scan, the iOS NFC prompt appears over the app.

To run the parser tests, use these commands from the project root.

```sh
cc -std=c11 -Wall -Wextra Tests/records.c TapLink/TLRecord.c -o records
./records
```

For more information, see Apple’s [Core NFC tag reader example](https://developer.apple.com/documentation/corenfc/building-an-nfc-tag-reader-app), [NFC tag-reading entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.nfc.readersession.formats), [Universal Links restrictions](https://developer.apple.com/documentation/uikit/uiapplication/openexternalurloptionskey/universallinksonly), and [associated domains documentation](https://developer.apple.com/documentation/xcode/supporting-associated-domains). Support for some sticker formats is based on [public examples](https://xiaohei.moe/post/2024/11/25/alipay-nfc-tag/). Actual terminals may use different formats.
