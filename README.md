# Multi-Location Tor Automate

راه‌اندازی چند کشور Tor روی یک سرور + اتصال به پنل **3x-ui**، به‌طوری که ترافیک هر کشور از **همان کشور** خارج شود.

> فایل اصلی پروژه فقط `bash.sh` است. هر جای دیگر (مثل `/usr/local/bin/tor-automate`) فقط یک **سیم‌لینک** به همین فایل است، پس با `git pull` همه‌چیز آپدیت می‌شود.

---

## ۱. پیش‌نیازها

| مورد | توضیح |
|---|---|
| سرور | Ubuntu / Debian با دسترسی `root` |
| پنل | 3x-ui نصب‌شده روی **همین سرور**، با دامنه و **HTTPS معتبر** |
| توکن API | از پنل: `Settings → Security → API Token` (روش احراز هویت: `Authorization: Bearer`) |
| پورت‌ها | یک رنج آزاد برای inbounds؛ برنامه خودش از `20000` به بالا انتخاب می‌کند |

نصب پیش‌نیازها با گزینه `[1]` انجام می‌شود (`tor`, `tor-geoipdb`, `curl`, `jq`, `openssl`, `cron`, ...).

---

## ۲. نصب / دریافت فایل

```bash
git clone git@github.com:farzadqavidel/multi-location.git /opt/multi-location
# یا اگر کلید SSH نداری:
# git clone https://github.com/farzadqavidel/multi-location.git /opt/multi-location

cd /opt/multi-location
sudo bash bash.sh
```

مسیر `/opt/multi-location` فقط یک پیشنهاد است؛ هر مسیر بدون **فاصله** (space) خوب است.

### یک بار: نصب موتور

در منو گزینه `[1] Install Engine & Core Tools` را بزن. این کار:

1. بسته‌های لازم را نصب می‌کند و سرویس پیش‌فرض `tor` را خاموش/غیرفعال می‌کند (چون هر کشور نمونه‌ی جدا دارد).
2. `/usr/local/bin/tor-automate` را به **همین فایل** سیم‌لینک می‌کند.
3. کرون auto-heal را می‌سازد: `/etc/cron.d/tor_automate_heal` هر ۳۰ دقیقه همان فایل را با `--auto-heal` اجرا می‌کند (نود مرده را ری‌استارت و IP را تازه می‌کند).

از این به بعد هم اجرای دستی، هم `tor-automate`، هم کرون، همه یک فایل را اجرا می‌کنند.

---

## ۳. اضافه کردن کشورها (نودها)

| گزینه | کار |
|---|---|
| `[4]` Add Location Node (Single) | یک کشور |
| `[5]` Bulk Add Nodes | چند کشور یا همه (`ALL`) |
| `[6]` View Active Nodes | وضعیت و IP خروجی هر نود |
| `[7]` Edit or Delete Nodes | ویرایش/حذف |
| `[p]` Pin Exit IP | قفل کردن IP خروجی |

هر کشور یک نمونه‌ی مستقل Tor روی پورت SOCKS خودش دارد (`BASE/node_<CODE>_<PORT>.conf`) و فایل وضعیت آن در `DATA_DIR/<CODE>_<PORT>/last_ip.txt` است.

### پین کردن IP خروجی

به‌صورت پیش‌فرض هر درخواست از یک رله‌ی تصادفی همان کشور می‌رود (`ExitNodes {US}`) ← تنوع زیاد، پینگ بهتر. اگر می‌خواهی **همیشه همان IP** باشد که در `[6]` نشان داده می‌شود:

- `[p] → [1]` پین کردن سریع (بدون تست سرعت)
- `[p] → [3]` **تست ۵ رله و پین کردن سریع‌ترین** (پیشنهادی؛ پین کردن رله‌ی کند باعث افت سرعت می‌شود)
- `[p] → [2]` برگشت به حالت چرخشی

---

## ۴. اتصال به پنل 3x-ui

`[9] Panel 3x-ui Integration` را بزن و یک بار وارد کن:

```
Panel URL: https://panel.example.com:2053
Admin API token: ********
```

- آدرس را **بدون** `/panel`، بدون یوزر/پس و بدون `?query` بده (مثلاً `https://panel.example.com:2053`، نه `https://.../panel`).
- فقط `https` با گواهی معتبر قبول می‌شود.
- آدرس و توکن در `BASE_DIR/private/xui-credentials.json` با دسترسی محدود ذخیره می‌شوند (رمزنگاری‌نشده — فایل را با کسی به اشتراک نگذار).

منوی پنل:

| گزینه | کار |
|---|---|
| `[1]` Add Countries to 3x-ui | برای کشورهای انتخابی، inbound + outbound + route می‌سازد |
| `[2]` Delete Managed Countries | کشورهای انتخاب‌شده را کامل پاک می‌کند |
| `[3]` View Managed Countries | لیست کشورهای مدیریت‌شده و وضعیتشان |
| `[4]` Recheck Connection and Certificate | تست دوباره اتصال و گواهی |
| `[5]` View Lock Status and Process ID | چه پروسی قفل عملیات را گرفته |
| `[6]` / `[7]` | تغییر آدرس/توکن — حذف اطلاعات ذخیره‌شده |

### هر کشور چه چیزی می‌سازد؟

| شیء | مقدار |
|---|---|
| inbound | `vless` + `tls` روی یک پورت آزاد `20000+`، tag = `inbound-<port>` (خود پنل تگ را این‌طور می‌سازد)، بدون کلاینت |
| outbound | `socks` با tag = `node-app-<CODE>` به `127.0.0.1:<پورت SOCKS آن کشور>` |
| route | `type=field`، `inboundTag=[inbound-<port>]` → `outboundTag=node-app-<CODE>` |

یعنی هر کلاینتی که بعداً روی آن inbound بسازی، از **خروجی Tor همان کشور** بیرون می‌آید و IP پنل/سرور را نمی‌بیند.

نکته‌ها:
- هیچ کلاینتی ساخته نمی‌شود؛ خودت از پنل اضافه می‌کنی.
- ذخیره‌ی قالب Xray توسط پنل بازنویسی می‌شود (ترتیب outbounds/rules، اضافه شدن قاعده‌ی `api`، و **تخت کردن** `settings.servers[0]` به `settings.address/port`)؛ برنامه تأیید خودش را بر همین اساس انجام می‌دهد و موفقیت را فقط وقتی اعلام می‌کند که outbound با همان tag/protocol/آدرس و پورت SOCKS و route مربوطه واقعاً در پنل باشد.
- بکاپ خودکار ساخته نمی‌شود. قبل از تغییرات مهم، خودت از پنل بکاپ بگیر: `Panel → Settings → Backup`.

---

## ۵. آپدیت

```bash
cd /opt/multi-location
git pull
sudo bash bash.sh
```

همین. فایل جدید همان فایل قبلی است و سیم‌لینک و کرون هم به همین مسیر اشاره می‌کنند؛ کپی‌ای در جای دیگری وجود ندارد.

اگر پوشه را جابه‌جا کردی، یک بار `[1] Install Engine & Core Tools` را بزن تا سیم‌لینک و کرون به مسیر جدید اشاره کنند.

---

## ۶. حذف / حذف کامل

- حذف کشورها از پنل: `[9] → [2] Delete Managed Countries` (outbound، route و inbound را پاک می‌کند).
- حذف کامل موتور: `[3] Uninstall System` — تور و کانفیگ‌ها (`BASE_DIR`, `DATA_DIR`) و کرون و سیم‌لینک را پاک می‌کند، ولی **فایل `bash.sh` خودت باقی می‌ماند**.

> برای پاک کردن بازمانده‌های یک اجرای نیمه‌کاره در پنل، کافی است همان کشور را دوباره Add کنی؛ اگر اشیای باقی‌مانده دقیقاً شکل خودِ برنامه را داشته باشند، خودکار پذیرفته و «already exists» گزارش می‌شوند.

---

## ۷. عیب‌یابی

| پیام | معنی و کار |
|---|---|
| `Error: Please run as root (sudo)` | با `sudo bash bash.sh` اجرا کن |
| `Access denied (HTTP 401/403)` | توکن API غلط است یا دسترسی ادمین ندارد |
| `API not found (HTTP 404)` | آدرس پنل یا base path اشتباه است |
| `Panel HTTPS certificate is invalid...` | گواهی دامنه معتبر نیست؛ اول آن را درست کن |
| `Xray update not confirmed: outbound node-app-XX is {...}` | پنل قالب را به شکلی ذخیره کرده که با آنچه فرستادیم نمی‌خواند؛ متن همان شیء را نگه دار و گزارش کن |
| `conflicting unmanaged tag or route; review required` | شیئی با تگ ما در پنل هست که شکل خودمان را ندارد؛ در `Panel → Xray Settings` دستی بررسی/پاک کن |
| `3x-ui lock is in use: PID ...` | یک اجرای دیگر در حال تغییر پنل است؛ `[5]` را ببین و صبر کن |
| نود IP نمی‌دهد | `[6]` را ببین؛ اگر مرده بود کرون تا ۳۰ دقیقه بعد ری‌استارتش می‌کند، یا سریع‌تر: `sudo systemctl restart cron` / `[7]` حذف و دوباره Add |

لاگ سریع:

```bash
ls /etc/tor/t_sin_nodes            # کانفیگ هر کشور
cat /var/lib/tor/t_sin_nodes/US_9082/last_ip.txt   # آخرین IP خروجی
pgrep -af node_                    # نمونه‌های در حال اجرا
tail -f /var/log/syslog | grep -i tor
```

---

## ساختار مسیرها

| مسیر | محتوا |
|---|---|
| `/etc/tor/t_sin_nodes/` | `node_<CODE>_<PORT>.conf` هر کشور + `private/` (اطلاعات پنل) + `state/xui-managed.json` |
| `/var/lib/tor/t_sin_nodes/<CODE>_<PORT>/` | دایرکتوری داده‌ی Tor و `last_ip.txt` |
| `/usr/local/bin/tor-automate` | سیم‌لینک به فایل اصلی |
| `/etc/cron.d/tor_automate_heal` | کرون auto-heal هر ۳۰ دقیقه |
