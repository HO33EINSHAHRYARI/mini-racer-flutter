# Apex Rush — Release v1.0.0 (versionCode 1)

Archive of the initial production builds submitted to **Cafe Bazaar** and **Myket**.

## Store Builds
| Store | File | Size (Bytes) | SHA-256 | IAP SDK |
|---|---|---|---|---|
| **Cafe Bazaar** | `ApexRush-v1.0.0-bazaar.apk` | `81,013,638` | `06AD8F9CC038933C247FA8D547CCAD3273CCC9860547917CD2FBFD0B40C8112B` | Poolakey `2.2.0` |
| **Myket** | `ApexRush-v1.0.0-myket.apk` | `82,030,431` | `F6AABFAAF21E198CF4EDD086F2E2A1E82F3685711040CE277490AB6F841E4488` | `myket-billing-client:1.19` |

## Common Specs
- **Package ID:** `ir.apexrush.game`
- **Version:** `1.0.0` (`versionCode = 1`)
- **SDK:** `minSdk = 24`, `targetSdk = 36`, `compileSdk = 36`
- **ABIs:** `arm64-v8a`, `armeabi-v7a`, `x86_64`
- **Signing Keystore:** `J:/HOSSEIN (1).jks` (`keyAlias = hossein`)
- **SKU:** `premium_pass` (`1,490,000` IRR / `149,000` Toman, non-consumable)
- **Backend Snapshot:** `api.php` (`85.1 KiB`, dual-store RSA verification for Bazaar & Myket, file caching, `.schema_v4`, static avatars)
- **Store Assets:** `bazaar_icon.png` (`1024x1024` transparent PNG) and `bazaar_screenshots/01_home.png`..`05_hangout.png` (`1080x1920` PNG)
