# WP-Toolkit-Login-Button-Sync

แก้ปัญหา **ปุ่ม Login** ใน cPanel WordPress Toolkit ที่ใช้งานไม่ได้หลังเปลี่ยนรหัสผ่านใน WordPress dashboard

## ปัญหา

เมื่อเปลี่ยนรหัสผ่าน admin ผ่าน WordPress dashboard ปุ่ม Login ใน WP Toolkit จะ **ใช้งานไม่ได้** — ให้ใส่รหัสผ่านใหม่ทุกครั้ง แทนที่จะ auto-login เข้าไปได้เลย

สาเหตุเกิดจาก WP Toolkit เก็บสำเนารหัสผ่านแยกไว้ภายใน เมื่อเปลี่ยนรหัสผ่านใน WordPress ตัว WP Toolkit ไม่รับรู้ — รหัสผ่านที่เก็บไว้ก็ล้าสมัย ปุ่ม Login จึงพัง

```
เปลี่ยนรหัสผ่านผ่าน WP Toolkit    → อัปเดตทั้ง WP DB + WP Toolkit ✓ (ปุ่ม Login ใช้ได้)
เปลี่ยนรหัสผ่านผ่าน WP Dashboard  → อัปเดตแค่ WP DB              ✗ (ปุ่ม Login พัง)
```

## วิธีแก้

Script นี้ใช้คำสั่ง `wp-toolkit --setup -generate-admin-password` เพื่อ sync รหัสผ่านให้ WP Toolkit รู้จัก credentials ล่าสุด โดยจะสแกน addon domains ทั้งหมด ตรวจว่า site ไหนต้อง sync แล้วแก้เฉพาะที่มีปัญหา — site ที่ปกติจะถูกข้ามไป

มีคำสั่ง `setup-cron` สำหรับตั้งให้รัน fix อัตโนมัติทุกวันตี 4 ไม่ต้องมานั่งรันเองอีก

## คุณสมบัติ

- สแกน addon domains ทั้งหมดจาก `/etc/userdomains` อัตโนมัติ
- กรองออก: main domains, cPanel subdomains, `nobody`, `*`
- รองรับ 2 โครงสร้าง path:
  - `/home/USERNAME/DOMAIN/`
  - `/home/USERNAME/public_html/DOMAIN/`
- **โหมด check**: ตรวจสอบอย่างเดียว ไม่เปลี่ยนอะไร
- **โหมด fix**: แก้เฉพาะ site ที่ต้อง sync ข้ามที่ปกติ
- **Cron**: รันทุกวัน ตั้งกี่ครั้งก็ไม่ซ้ำซ้อน
- มี spinner + progress bar + แสดงเวลาที่ใช้
- สร้าง report และ log ไว้ใน `/var/log/wp-toolkit-sync/`

## ความต้องการ

- เซิร์ฟเวอร์ cPanel/WHM ที่ติดตั้ง WordPress Toolkit
- SSH เข้าด้วย root
- มี `/usr/local/bin/wp-toolkit` (มาพร้อม WP Toolkit อยู่แล้ว)

## ติดตั้ง

```bash
curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Installed"
```

## ขั้นตอนการใช้งาน (ทำทีละขั้น)

### ขั้นตอนที่ 1: SSH เข้าเซิร์ฟเวอร์

```bash
ssh root@IP_เซิร์ฟเวอร์
```

### ขั้นตอนที่ 2: ดาวน์โหลดและติดตั้ง

```bash
curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Installed"
```

ถ้าขึ้น `✓ Installed` = สำเร็จ

### ขั้นตอนที่ 3: ตรวจสอบ (ยังไม่แก้อะไร)

```bash
wp-toolkit-login-button-sync.sh check
```

ตัวอย่างผลลัพธ์:

```
  ✓ OK (synced):          1850    ← ปุ่ม Login ใช้ได้อยู่แล้ว
  ! Need sync:            412     ← ต้องแก้
  ✗ Broken/Error:         23      ← site มีปัญหา
  → No WordPress/Toolkit: 89      ← ไม่มี WordPress
```

### ขั้นตอนที่ 4: ทดสอบก่อนแก้จริง (ยังไม่แก้อะไร)

```bash
wp-toolkit-login-button-sync.sh fix --dry-run
```

### ขั้นตอนที่ 5: แก้ไขจริง

```bash
wp-toolkit-login-button-sync.sh fix
```

จะถามว่า `ดำเนินการ? (y/N):` → พิมพ์ `y` แล้วกด Enter

### ขั้นตอนที่ 6: ตั้ง cron รันอัตโนมัติทุกวัน ตี 4

```bash
wp-toolkit-login-button-sync.sh setup-cron
```

### ขั้นตอนที่ 7: ตรวจว่า cron เข้าจริง

```bash
crontab -l | grep wp-toolkit
```

ต้องเห็นบรรทัดนี้:

```
0 4 * * * /usr/local/sbin/wp-toolkit-login-button-sync.sh fix --yes >> /var/log/wp-toolkit-sync/daily.log 2>&1
```

เห็น = เสร็จสมบูรณ์ ไม่ต้องทำอะไรอีก ✓

## คำสั่งทั้งหมด (สรุปรวม)

```bash
# 1) SSH เข้าเซิร์ฟเวอร์
ssh root@IP_เซิร์ฟเวอร์

# 2) ดาวน์โหลด
curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Installed"

# 3) ตรวจสอบ
wp-toolkit-login-button-sync.sh check

# 4) ทดสอบ
wp-toolkit-login-button-sync.sh fix --dry-run

# 5) แก้จริง (พิมพ์ y แล้ว Enter)
wp-toolkit-login-button-sync.sh fix

# 6) ตั้ง cron
wp-toolkit-login-button-sync.sh setup-cron

# 7) ตรวจ cron
crontab -l | grep wp-toolkit
```

## ตารางคำสั่ง

| คำสั่ง | คำอธิบาย |
|---|---|
| `check` | สแกนทุก addon domain แล้วแสดงสถานะ (ไม่แก้อะไร) |
| `check --user USERNAME` | ตรวจเฉพาะ cPanel user ที่ระบุ |
| `fix` | แก้ site ที่ต้อง sync (ถาม confirm ก่อน) |
| `fix --yes` | แก้โดยไม่ถาม (สำหรับ cron) |
| `fix --dry-run` | แสดงว่าจะแก้อะไรบ้าง แต่ยังไม่แก้จริง |
| `fix --user USERNAME` | แก้เฉพาะ cPanel user ที่ระบุ |
| `setup-cron` | ตั้ง cron รันทุกวัน ตี 4 (ตั้งกี่ครั้งก็ไม่ซ้ำ) |
| `remove-cron` | ลบ cron ออก |

## อัปเดต

รันคำสั่งติดตั้งอีกครั้ง จะ overwrite ไฟล์เก่าให้เลย:

```bash
curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Updated"
```

ไม่ต้องตั้ง cron ใหม่ — cron ที่ตั้งไว้ชี้ไปที่ไฟล์เดิมอยู่แล้ว

## ดู Log

```bash
# log ของ cron รายวัน
cat /var/log/wp-toolkit-sync/daily.log

# ดู report ล่าสุด
ls -lt /var/log/wp-toolkit-sync/report-*.txt | head -5

# อ่าน report
cat /var/log/wp-toolkit-sync/report-20260401_040001.txt
```

## หลักการทำงาน

```
/etc/userdomains + /etc/trueuserdomains
  ↓
กรอง: เอาเฉพาะ addon domains
(ตัดออก: main domains, cPanel subdomains, nobody, *, .cp:)
  ↓
แต่ละ addon domain → เช็ค 2 paths:
  /home/USERNAME/DOMAIN/wp-config.php
  /home/USERNAME/public_html/DOMAIN/wp-config.php
  ↓
หา WP Toolkit instance ID ที่ตรงกับ domain
  ↓
ตรวจ: WP Toolkit มี credentials ที่ใช้ได้หรือไม่?
  ↓
  OK         → ข้าม (ปุ่ม Login ใช้ได้อยู่แล้ว)
  NEED_SYNC  → รัน: wp-toolkit --setup -generate-admin-password
  BROKEN     → ลองแก้ ถ้าไม่ได้ก็ report
  NO_WP      → ข้าม (ไม่ใช่ WordPress site)
  ↓
Report + Log
```

## ถอนการติดตั้ง

```bash
# ลบ cron
wp-toolkit-login-button-sync.sh remove-cron

# ลบ script
rm -f /usr/local/sbin/wp-toolkit-login-button-sync.sh

# ลบ log (ถ้าต้องการ)
rm -rf /var/log/wp-toolkit-sync/
```

## ทำไม Softaculous ไม่มีปัญหานี้

Softaculous ใช้กลไก login คนละแบบ — มันสร้าง WordPress auth cookie โดยตรงจาก user ID โดยไม่ต้องใช้รหัสผ่านเลย ในขณะที่ WP Toolkit ใช้รหัสผ่านที่เก็บไว้ในการ login ดังนั้นเมื่อรหัสผ่านถูกเปลี่ยนนอก WP Toolkit ก็เลยพัง

## License

MIT
