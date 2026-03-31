#!/bin/bash
#===============================================================================
# wp-toolkit-login-button-sync.sh v1.1
#
# แก้ปัญหา: ปุ่ม Login ใน WP Toolkit ไม่ sync password
#           เมื่อเปลี่ยน User/Password ใน WordPress dashboard
#
# สาเหตุ:  WP Toolkit เก็บสำเนา password แยก — ไม่มี sync กลับจาก WordPress
#           เปลี่ยน password ใน WP dashboard → WP Toolkit ยังเก็บ password เก่า
#           → ปุ่ม Login ใช้ password เก่า → login ไม่ได้
#
# รองรับ 2 path structures:
#   - /home/USERNAME/DOMAIN/
#   - /home/USERNAME/public_html/DOMAIN/
#
# อ่าน addon domains จาก /etc/userdomains + /etc/trueuserdomains
#
# Install:
#   curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/wp-toolkit-login-button-sync.sh -o /usr/local/sbin/wp-toolkit-login-button-sync.sh && chmod +x /usr/local/sbin/wp-toolkit-login-button-sync.sh && echo "✓ Installed"
#
# Usage:
#   wp-toolkit-login-button-sync.sh check                       # ตรวจสอบทั้งหมด
#   wp-toolkit-login-button-sync.sh check --user y2026m02sv01   # เฉพาะ user
#   wp-toolkit-login-button-sync.sh fix                         # แก้ไขทั้งหมด (ถาม confirm)
#   wp-toolkit-login-button-sync.sh fix --yes                   # แก้ไขทั้งหมด (ไม่ถาม, สำหรับ cron)
#   wp-toolkit-login-button-sync.sh fix --user y2026m02sv01     # เฉพาะ user
#   wp-toolkit-login-button-sync.sh fix --dry-run               # ทดสอบก่อน
#   wp-toolkit-login-button-sync.sh setup-cron                  # ตั้ง cron รันทุกวัน ตี 4
#
# GitHub: https://github.com/AnonymousVS/WP-Toolkit-Login-Button-Sync
# Author: AnonymousVS
#===============================================================================

set -uo pipefail

# ==============================================================================
# Configuration
# ==============================================================================
SCRIPT_NAME="wp-toolkit-login-button-sync.sh"
SCRIPT_PATH="/usr/local/sbin/${SCRIPT_NAME}"
WPTK="/usr/local/bin/wp-toolkit"
USERDOMAINS="/etc/userdomains"
TRUEUSERDOMAINS="/etc/trueuserdomains"
LOG_DIR="/var/log/wp-toolkit-sync"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
LOG_FILE="${LOG_DIR}/sync-${TIMESTAMP}.log"
REPORT_FILE="${LOG_DIR}/report-${TIMESTAMP}.txt"
CRON_SCHEDULE="0 4 * * *"
CRON_CMD="${SCRIPT_PATH} fix --yes >> ${LOG_DIR}/daily.log 2>&1"
SLEEP_BETWEEN=0.2

# Colors
R='\033[0;31m'; G='\033[0;32m'; Y='\033[1;33m'
B='\033[0;34m'; C='\033[0;36m'; W='\033[1;37m'; N='\033[0m'

# Counters
declare -i TOTAL=0 NEED_SYNC=0 ALREADY_OK=0 NO_WP=0 BROKEN=0
declare -i FIXED=0 FIX_FAILED=0 SKIPPED=0

# Options
DRY_RUN=false
FILTER_USER=""
COMMAND=""
AUTO_YES=false

# ==============================================================================
# Usage
# ==============================================================================
usage() {
    cat << EOF

WP Toolkit Login Button Sync — แก้ปุ่ม Login ใน WP Toolkit ไม่ sync password

Usage: ${SCRIPT_NAME} <COMMAND> [OPTIONS]

COMMANDS:
  check       ตรวจสอบทุก addon domain ว่าปุ่ม Login sync อยู่หรือไม่
              (ไม่เปลี่ยนอะไร แค่ report)
  fix         แก้ไข — sync password ให้ปุ่ม Login ใช้ได้
              (เฉพาะ site ที่ตรวจแล้วว่าต้อง sync)
  setup-cron  ตั้ง cron รันทุกวัน ตี 4 อัตโนมัติ
              (รันกี่ครั้งก็ไม่ซ้ำซ้อน)

OPTIONS:
  --user <cpanel_user>   เฉพาะ cPanel user ที่ระบุ
  --dry-run              (สำหรับ fix) ทดสอบก่อน ไม่เปลี่ยนจริง
  --yes                  ไม่ถาม confirm (สำหรับ cron)
  --help                 แสดงข้อความนี้

PATH STRUCTURES (รองรับทั้งคู่):
  /home/USERNAME/DOMAIN/
  /home/USERNAME/public_html/DOMAIN/

INSTALL + SETUP (ครั้งแรก):
  # ติดตั้ง
  curl -sL https://raw.githubusercontent.com/AnonymousVS/WP-Toolkit-Login-Button-Sync/main/${SCRIPT_NAME} -o ${SCRIPT_PATH} && chmod +x ${SCRIPT_PATH} && echo "✓ Installed"

  # ตรวจสอบก่อน
  ${SCRIPT_NAME} check

  # แก้ไข
  ${SCRIPT_NAME} fix

  # ตั้ง cron (รันทุกวัน ตี 4)
  ${SCRIPT_NAME} setup-cron

EOF
    exit 0
}

# ==============================================================================
# Logging
# ==============================================================================
log() {
    local lvl="$1"; shift
    echo "$(date '+%H:%M:%S') [${lvl}] $*" >> "$LOG_FILE"
}

msg_ok()   { echo -e "  ${G}[✓]${N} $*"; log OK "$*"; }
msg_warn() { echo -e "  ${Y}[!]${N} $*"; log WARN "$*"; }
msg_err()  { echo -e "  ${R}[✗]${N} $*"; log ERR "$*"; }
msg_skip() { echo -e "  ${C}[→]${N} $*"; log SKIP "$*"; }
msg_info() { echo -e "  ${B}[i]${N} $*"; log INFO "$*"; }

progress() {
    local current=$1 total=$2 domain=$3 status=$4
    local pct=0
    (( total > 0 )) && pct=$(( current * 100 / total ))
    local bar_len=30
    local filled=$(( pct * bar_len / 100 ))
    local empty=$(( bar_len - filled ))
    local bar
    bar=$(printf '%0.s█' $(seq 1 $filled 2>/dev/null) ; printf '%0.s░' $(seq 1 $empty 2>/dev/null))
    printf "\r  ${C}[%3d%%]${N} ${bar} %d/%d  %-40s %s" "$pct" "$current" "$total" "$domain" "$status"
}

# ==============================================================================
# Pre-checks
# ==============================================================================
check_requirements() {
    [[ $EUID -ne 0 ]] && { echo -e "${R}Error: ต้องรัน root${N}"; exit 1; }
    [[ ! -x "$WPTK" ]] && { echo -e "${R}Error: ไม่พบ ${WPTK}${N}"; exit 1; }
    [[ ! -f "$USERDOMAINS" ]] && { echo -e "${R}Error: ไม่พบ ${USERDOMAINS}${N}"; exit 1; }
    [[ ! -f "$TRUEUSERDOMAINS" ]] && { echo -e "${R}Error: ไม่พบ ${TRUEUSERDOMAINS}${N}"; exit 1; }
    mkdir -p "$LOG_DIR"
}

# check เฉพาะ root (สำหรับ setup-cron ที่ไม่ต้องตรวจ WPTK/userdomains)
check_root() {
    [[ $EUID -ne 0 ]] && { echo -e "${R}Error: ต้องรัน root${N}"; exit 1; }
    mkdir -p "$LOG_DIR"
}

# ==============================================================================
# Build WP Toolkit instance index (ID → path mapping)
# ทำครั้งเดียว เก็บใน associative array เพื่อ lookup เร็ว
# ==============================================================================
declare -A WPTK_PATH_TO_ID=()
declare -A WPTK_ID_TO_URL=()

build_wptk_index() {
    echo -e "  ${B}[i]${N} กำลังสร้าง WP Toolkit instance index..."

    local count=0
    while IFS= read -r line; do
        local id url
        id=$(echo "$line" | awk '{print $1}')
        [[ -z "$id" || ! "$id" =~ ^[0-9]+$ ]] && continue

        url=$(echo "$line" | awk '{print $2}')
        WPTK_ID_TO_URL["$id"]="$url"

        # ดึง path ของ instance
        local info
        info=$($WPTK --info -instance-id "$id" 2>/dev/null) || continue
        local path
        path=$(echo "$info" | grep -i "path" | head -1 | awk '{print $NF}' | sed 's|/$||')

        if [[ -n "$path" ]]; then
            WPTK_PATH_TO_ID["$path"]="$id"
            WPTK_PATH_TO_ID["${path}/"]="$id"
        fi

        ((count++))
    done < <($WPTK --list 2>/dev/null | awk 'NR>1')

    echo -e "  ${B}[i]${N} พบ ${C}${count}${N} instances ใน WP Toolkit"
    echo ""
}

# ==============================================================================
# Get addon domains จาก /etc/userdomains
# กรองออก: main domains, cPanel subdomains, nobody, .cp:, *
# ผลลัพธ์: DOMAIN USERNAME
# ==============================================================================
get_addon_domains() {
    # เก็บ main domains ใน array สำหรับ matching
    declare -A main_domains=()
    while IFS=': ' read -r domain user rest; do
        domain=$(echo "$domain" | tr -d '[:space:]')
        user=$(echo "$user" | tr -d '[:space:]')
        [[ -n "$domain" && -n "$user" ]] && main_domains["$domain"]="$user"
    done < "$TRUEUSERDOMAINS"

    # อ่าน /etc/userdomains แล้วกรอง
    while IFS=': ' read -r domain user rest; do
        domain=$(echo "$domain" | tr -d '[:space:]')
        user=$(echo "$user" | tr -d '[:space:]')

        # กรองออก: ว่าง
        [[ -z "$domain" || -z "$user" ]] && continue

        # กรองออก: nobody, *, .cp:
        [[ "$user" == "nobody" ]] && continue
        [[ "$domain" == "*" ]] && continue
        [[ "$domain" == *".cp:"* ]] && continue

        # กรองออก: main domain (อยู่ใน trueuserdomains)
        [[ -n "${main_domains[$domain]:-}" ]] && continue

        # กรองออก: cPanel internal subdomains (SUBDOMAIN.mainDomain)
        local is_cpanel_sub=false
        for main_dom in "${!main_domains[@]}"; do
            if [[ "$domain" == *".${main_dom}" ]]; then
                is_cpanel_sub=true
                break
            fi
        done
        $is_cpanel_sub && continue

        # กรอง user ถ้าระบุ
        [[ -n "$FILTER_USER" && "$user" != "$FILTER_USER" ]] && continue

        echo "${domain} ${user}"
    done < "$USERDOMAINS"
}

# ==============================================================================
# หา WordPress document root จาก 2 path structures
# Return: path ที่มี wp-config.php หรือ empty string
# ==============================================================================
find_wp_root() {
    local user="$1" domain="$2"

    # Path แบบที่ 1: /home/USERNAME/DOMAIN/
    local path1="/home/${user}/${domain}"
    if [[ -f "${path1}/wp-config.php" ]]; then
        echo "$path1"
        return 0
    fi

    # Path แบบที่ 2: /home/USERNAME/public_html/DOMAIN/
    local path2="/home/${user}/public_html/${domain}"
    if [[ -f "${path2}/wp-config.php" ]]; then
        echo "$path2"
        return 0
    fi

    return 1
}

# ==============================================================================
# หา WP Toolkit instance ID จาก document root path
# ==============================================================================
find_wptk_instance() {
    local wp_root="$1"
    local norm_path
    norm_path=$(echo "$wp_root" | sed 's|/$||')

    # ลอง exact match จาก index ก่อน (เร็วที่สุด)
    local id="${WPTK_PATH_TO_ID[$norm_path]:-}"
    [[ -n "$id" ]] && { echo "$id"; return 0; }

    id="${WPTK_PATH_TO_ID[${norm_path}/]:-}"
    [[ -n "$id" ]] && { echo "$id"; return 0; }

    # Fallback: grep จาก --list โดยใช้ domain จาก path
    local domain
    domain=$(basename "$norm_path")
    id=$($WPTK --list 2>/dev/null | grep -i "$domain" | awk '{print $1}' | head -1)
    [[ -n "$id" ]] && { echo "$id"; return 0; }

    return 1
}

# ==============================================================================
# ทดสอบว่า WP Toolkit Login button ใช้งานได้หรือไม่
# Return: 0=OK (sync แล้ว), 1=NEED_SYNC, 2=BROKEN/ERROR
# ==============================================================================
check_login_status() {
    local instance_id="$1"

    # ดึง info ของ instance
    local info
    info=$($WPTK --info -instance-id "$instance_id" 2>&1)
    local rc=$?

    # ตรวจว่า instance broken หรือไม่
    if [[ $rc -ne 0 ]] || echo "$info" | grep -qi "broken\|error\|failed"; then
        return 2
    fi

    # ตรวจว่ามี admin user หรือไม่ผ่าน wp-cli
    local admin_check
    admin_check=$($WPTK --wp-cli -instance-id "$instance_id" -- user list \
        --role=administrator --fields=ID,user_login --format=csv 2>&1)
    local admin_rc=$?

    if [[ $admin_rc -ne 0 ]]; then
        return 2  # site broken หรือ wp-cli ใช้ไม่ได้
    fi

    # ตรวจว่ามี admin user อย่างน้อย 1 คน
    local admin_count
    admin_count=$(echo "$admin_check" | grep -c "," 2>/dev/null || echo 0)
    if [[ $admin_count -eq 0 ]]; then
        return 2  # ไม่มี admin user
    fi

    # ตรวจว่า WP Toolkit มี stored password หรือไม่
    if echo "$info" | grep -qi "administrator.*password\|password.*stored\|credentials"; then
        return 0  # OK
    fi

    # ถ้าไม่แน่ใจ → mark เป็น NEED_SYNC (safe default)
    return 1
}

# ==============================================================================
# Sync password ผ่าน WP Toolkit CLI
# ==============================================================================
sync_instance_password() {
    local instance_id="$1"
    local result

    # Step 1: ลอง -generate-admin-password (วิธีที่ดีที่สุด)
    result=$($WPTK --setup -instance-id "$instance_id" -generate-admin-password 2>&1)
    if [[ $? -eq 0 ]]; then
        echo "OK"
        return 0
    fi

    # Step 2: Fallback — หา admin username แล้วระบุ
    local admin_login
    admin_login=$($WPTK --wp-cli -instance-id "$instance_id" -- user list \
        --role=administrator --field=user_login 2>/dev/null | head -1 | tr -d '[:space:]')

    if [[ -n "$admin_login" ]]; then
        result=$($WPTK --setup -instance-id "$instance_id" \
            -generate-admin-password \
            -admin-login "$admin_login" 2>&1)
        if [[ $? -eq 0 ]]; then
            echo "OK (admin: ${admin_login})"
            return 0
        fi
    fi

    echo "FAILED: ${result}"
    return 1
}

# ==============================================================================
# COMMAND: setup-cron — ตั้ง cron รันทุกวัน ตี 4
# รันกี่ครั้งก็ไม่ซ้ำซ้อน (ลบเก่าก่อน แล้วเพิ่มใหม่)
# ==============================================================================
cmd_setup_cron() {
    echo ""
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo -e "${C}  Setup Cron — รันทุกวัน ตี 4${N}"
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo ""

    # ตรวจว่า script อยู่ใน /usr/local/sbin/ หรือไม่
    if [[ ! -f "$SCRIPT_PATH" ]]; then
        echo -e "  ${Y}[!]${N} ไม่พบ script ที่ ${SCRIPT_PATH}"
        echo -e "  ${Y}[!]${N} กำลัง copy ไปวาง..."
        local current_script
        current_script=$(readlink -f "$0")
        cp "$current_script" "$SCRIPT_PATH"
        chmod +x "$SCRIPT_PATH"
        echo -e "  ${G}[✓]${N} Copy สำเร็จ: ${SCRIPT_PATH}"
        echo ""
    fi

    # ลบ cron เก่าที่มีชื่อ script นี้ออกก่อน แล้วเพิ่มใหม่
    # → รันกี่ครั้งก็ได้ cron แค่ 1 บรรทัดเสมอ
    local cron_line="${CRON_SCHEDULE} ${CRON_CMD}"

    (crontab -l 2>/dev/null | grep -v "wp-toolkit-login-button-sync"; echo "$cron_line") | crontab -

    # ตรวจว่าเข้าแล้ว
    if crontab -l 2>/dev/null | grep -q "wp-toolkit-login-button-sync"; then
        echo -e "  ${G}[✓]${N} Cron ตั้งเรียบร้อย"
        echo ""
        echo -e "  Schedule:  ${W}ทุกวัน ตี 4:00${N}"
        echo -e "  Command:   ${B}${SCRIPT_PATH} fix --yes${N}"
        echo -e "  Log:       ${B}${LOG_DIR}/daily.log${N}"
        echo ""
        echo -e "  ${C}ตรวจสอบ cron:${N}  crontab -l | grep wp-toolkit"
        echo -e "  ${C}ลบ cron:${N}       ${SCRIPT_NAME} remove-cron"
    else
        echo -e "  ${R}[✗]${N} ตั้ง cron ไม่สำเร็จ"
    fi

    echo ""
}

# ==============================================================================
# COMMAND: remove-cron — ลบ cron ออก
# ==============================================================================
cmd_remove_cron() {
    echo ""
    (crontab -l 2>/dev/null | grep -v "wp-toolkit-login-button-sync") | crontab -

    if ! crontab -l 2>/dev/null | grep -q "wp-toolkit-login-button-sync"; then
        echo -e "  ${G}[✓]${N} Cron ถูกลบเรียบร้อย"
    else
        echo -e "  ${R}[✗]${N} ลบ cron ไม่สำเร็จ"
    fi
    echo ""
}

# ==============================================================================
# COMMAND: check — ตรวจสอบทุก addon domain
# ==============================================================================
cmd_check() {
    echo ""
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo -e "${C}  WP Toolkit Login Button Sync — CHECK MODE${N}"
    echo -e "${C}  ตรวจสอบว่า addon domain ไหนที่ปุ่ม Login ไม่ sync password${N}"
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo ""
    [[ -n "$FILTER_USER" ]] && echo -e "  Filter: ${C}${FILTER_USER}${N}" && echo ""

    # Build index
    build_wptk_index

    # อ่าน addon domains
    echo -e "  ${B}[i]${N} กำลังอ่าน addon domains จาก ${USERDOMAINS}..."
    local domains=()
    while IFS=' ' read -r domain user; do
        domains+=("${domain}|${user}")
    done < <(get_addon_domains)

    TOTAL=${#domains[@]}
    echo -e "  ${B}[i]${N} พบ ${C}${TOTAL}${N} addon domains"
    echo ""

    [[ $TOTAL -eq 0 ]] && { echo -e "  ${Y}ไม่พบ addon domain${N}"; return; }

    # Report header
    {
        echo "WP Toolkit Login Button Sync Report"
        echo "Generated: $(date)"
        echo "Server: $(hostname)"
        [[ -n "$FILTER_USER" ]] && echo "Filter: ${FILTER_USER}"
        echo "============================================================"
        echo ""
        printf "%-35s %-18s %-8s %-12s %s\n" "DOMAIN" "USER" "WPT_ID" "STATUS" "PATH"
        printf "%-35s %-18s %-8s %-12s %s\n" \
            "-----------------------------------" \
            "------------------" \
            "--------" \
            "------------" \
            "----"
    } > "$REPORT_FILE"

    local n=0
    for entry in "${domains[@]}"; do
        IFS='|' read -r domain user <<< "$entry"
        ((n++))

        # หา WordPress root
        local wp_root
        wp_root=$(find_wp_root "$user" "$domain")

        if [[ -z "$wp_root" ]]; then
            progress $n $TOTAL "$domain" "${Y}no-wp${N}"
            printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "-" "NO_WP" "-" >> "$REPORT_FILE"
            ((NO_WP++))
            continue
        fi

        # หา WP Toolkit instance ID
        local instance_id
        instance_id=$(find_wptk_instance "$wp_root") || instance_id=""

        if [[ -z "$instance_id" ]]; then
            progress $n $TOTAL "$domain" "${Y}no-wptk${N}"
            printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "-" "NO_WPTK" "$wp_root" >> "$REPORT_FILE"
            ((NO_WP++))
            continue
        fi

        # ตรวจ login status
        check_login_status "$instance_id"
        local status=$?

        case $status in
            0)
                progress $n $TOTAL "$domain" "${G}ok${N}     "
                printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "OK" "$wp_root" >> "$REPORT_FILE"
                ((ALREADY_OK++))
                ;;
            1)
                progress $n $TOTAL "$domain" "${Y}need-sync${N}"
                printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "NEED_SYNC" "$wp_root" >> "$REPORT_FILE"
                ((NEED_SYNC++))
                ;;
            2)
                progress $n $TOTAL "$domain" "${R}broken${N}  "
                printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "BROKEN" "$wp_root" >> "$REPORT_FILE"
                ((BROKEN++))
                ;;
        esac

        sleep "$SLEEP_BETWEEN"
    done

    # Clear progress line
    printf "\r%80s\r" ""
    echo ""

    # Summary
    {
        echo ""
        echo "============================================================"
        echo "SUMMARY"
        echo "============================================================"
        echo "Total addon domains:  ${TOTAL}"
        echo "OK (synced):          ${ALREADY_OK}"
        echo "Need sync:            ${NEED_SYNC}"
        echo "Broken/Error:         ${BROKEN}"
        echo "No WordPress:         ${NO_WP}"
    } >> "$REPORT_FILE"

    print_check_summary
}

# ==============================================================================
# COMMAND: fix — sync password ให้ site ที่ต้องการ
# ==============================================================================
cmd_fix() {
    echo ""
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo -e "${C}  WP Toolkit Login Button Sync — FIX MODE${N}"
    echo -e "${C}  Sync password ให้ปุ่ม Login ใช้งานได้${N}"
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo ""
    $DRY_RUN && echo -e "  ${Y}*** DRY RUN — ไม่เปลี่ยนอะไรจริง ***${N}" && echo ""
    [[ -n "$FILTER_USER" ]] && echo -e "  Filter: ${C}${FILTER_USER}${N}" && echo ""

    echo -e "  ${Y}วิธีการ: ใช้ wp-toolkit --setup -generate-admin-password${N}"
    echo -e "  ${Y}สร้าง random password ให้แต่ละ site → WP Toolkit จำได้${N}"
    echo -e "  ${Y}→ ปุ่ม Login จะทำงานได้ทันที (SSO auto-login)${N}"
    echo ""

    # Build index
    build_wptk_index

    # อ่าน addon domains
    echo -e "  ${B}[i]${N} กำลังอ่าน addon domains..."
    local domains=()
    while IFS=' ' read -r domain user; do
        domains+=("${domain}|${user}")
    done < <(get_addon_domains)

    TOTAL=${#domains[@]}
    echo -e "  ${B}[i]${N} พบ ${C}${TOTAL}${N} addon domains"
    echo ""

    [[ $TOTAL -eq 0 ]] && { echo -e "  ${Y}ไม่พบ addon domain${N}"; return; }

    # Confirm (ข้ามถ้า --yes หรือ --dry-run)
    if ! $DRY_RUN && ! $AUTO_YES; then
        echo -e "  ${Y}จะตรวจสอบแต่ละ site ก่อน — เฉพาะ site ที่ต้อง sync เท่านั้นจะถูกแก้${N}"
        echo ""
        read -p "  ดำเนินการ? (y/N): " confirm
        [[ "$confirm" != "y" && "$confirm" != "Y" ]] && { echo "  ยกเลิก"; return; }
        echo ""
    fi

    # Report header
    {
        echo "WP Toolkit Login Button Sync Fix Report"
        echo "Generated: $(date)"
        echo "Dry Run: ${DRY_RUN}"
        echo "============================================================"
        echo ""
        printf "%-35s %-18s %-8s %-12s %s\n" "DOMAIN" "USER" "WPT_ID" "ACTION" "RESULT"
        printf "%-35s %-18s %-8s %-12s %s\n" \
            "-----------------------------------" \
            "------------------" \
            "--------" \
            "------------" \
            "------"
    } > "$REPORT_FILE"

    local n=0
    for entry in "${domains[@]}"; do
        IFS='|' read -r domain user <<< "$entry"
        ((n++))

        # หา WordPress root
        local wp_root
        wp_root=$(find_wp_root "$user" "$domain")

        if [[ -z "$wp_root" ]]; then
            progress $n $TOTAL "$domain" "${C}skip(no-wp)${N}"
            printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "-" "SKIP" "no WordPress" >> "$REPORT_FILE"
            ((SKIPPED++))
            continue
        fi

        # หา WP Toolkit instance ID
        local instance_id
        instance_id=$(find_wptk_instance "$wp_root") || instance_id=""

        if [[ -z "$instance_id" ]]; then
            progress $n $TOTAL "$domain" "${C}skip(no-wptk)${N}"
            printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "-" "SKIP" "not in WP Toolkit" >> "$REPORT_FILE"
            ((SKIPPED++))
            continue
        fi

        # ตรวจ status ก่อน
        check_login_status "$instance_id"
        local status=$?

        case $status in
            0)
                # OK แล้ว — ไม่ต้อง sync
                progress $n $TOTAL "$domain" "${G}ok(synced)${N} "
                printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "ALREADY_OK" "-" >> "$REPORT_FILE"
                ((ALREADY_OK++))
                ;;
            1)
                # ต้อง sync
                if $DRY_RUN; then
                    progress $n $TOTAL "$domain" "${Y}[DRY]sync${N}  "
                    printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "DRY_SYNC" "-" >> "$REPORT_FILE"
                    ((NEED_SYNC++))
                else
                    progress $n $TOTAL "$domain" "${Y}syncing...${N}"
                    local result
                    result=$(sync_instance_password "$instance_id")
                    if [[ "$result" == OK* ]]; then
                        progress $n $TOTAL "$domain" "${G}fixed ✓${N}    "
                        printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "FIXED" "$result" >> "$REPORT_FILE"
                        ((FIXED++))
                    else
                        progress $n $TOTAL "$domain" "${R}failed ✗${N}  "
                        printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "FAILED" "$result" >> "$REPORT_FILE"
                        ((FIX_FAILED++))
                    fi
                fi
                ;;
            2)
                # Broken — ลอง sync ดูก่อน อาจจะแก้ได้
                if $DRY_RUN; then
                    progress $n $TOTAL "$domain" "${R}[DRY]broken${N}"
                    printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "DRY_BROKEN" "-" >> "$REPORT_FILE"
                    ((BROKEN++))
                else
                    progress $n $TOTAL "$domain" "${Y}try-fix...${N}"
                    local result
                    result=$(sync_instance_password "$instance_id")
                    if [[ "$result" == OK* ]]; then
                        progress $n $TOTAL "$domain" "${G}recovered✓${N}"
                        printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "RECOVERED" "$result" >> "$REPORT_FILE"
                        ((FIXED++))
                    else
                        progress $n $TOTAL "$domain" "${R}broken ✗${N}  "
                        printf "%-35s %-18s %-8s %-12s %s\n" "$domain" "$user" "$instance_id" "BROKEN" "$result" >> "$REPORT_FILE"
                        ((BROKEN++))
                    fi
                fi
                ;;
        esac

        sleep "$SLEEP_BETWEEN"
    done

    # Clear progress line
    printf "\r%80s\r" ""
    echo ""

    # Summary to report
    {
        echo ""
        echo "============================================================"
        echo "SUMMARY"
        echo "============================================================"
        echo "Total addon domains:  ${TOTAL}"
        echo "Already OK:           ${ALREADY_OK}"
        echo "Fixed:                ${FIXED}"
        echo "Need sync (dry-run):  ${NEED_SYNC}"
        echo "Fix failed:           ${FIX_FAILED}"
        echo "Broken:               ${BROKEN}"
        echo "Skipped (no WP):      ${SKIPPED}"
    } >> "$REPORT_FILE"

    print_fix_summary
}

# ==============================================================================
# Summaries
# ==============================================================================
print_check_summary() {
    echo ""
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo -e "${C}  CHECK RESULTS${N}"
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo ""
    echo -e "  Total addon domains:   ${W}${TOTAL}${N}"
    echo ""
    echo -e "  ${G}✓${N} OK (synced):          ${G}${ALREADY_OK}${N}"
    echo -e "  ${Y}!${N} Need sync:            ${Y}${NEED_SYNC}${N}"
    echo -e "  ${R}✗${N} Broken/Error:         ${R}${BROKEN}${N}"
    echo -e "  ${C}→${N} No WordPress/Toolkit: ${C}${NO_WP}${N}"
    echo ""

    if [[ $NEED_SYNC -gt 0 ]]; then
        echo -e "  ${Y}→ มี ${NEED_SYNC} site ที่ต้อง sync password${N}"
        echo -e "  ${Y}  รัน: ${SCRIPT_NAME} fix${N}"
        echo ""
    fi

    echo -e "  Report: ${B}${REPORT_FILE}${N}"
    echo -e "  Log:    ${B}${LOG_FILE}${N}"
    echo ""
}

print_fix_summary() {
    echo ""
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo -e "${C}  FIX RESULTS${N}"
    echo -e "${C}══════════════════════════════════════════════════════════════════${N}"
    echo ""
    echo -e "  Total addon domains:   ${W}${TOTAL}${N}"
    echo ""
    echo -e "  ${G}✓${N} Already OK:           ${G}${ALREADY_OK}${N}"
    echo -e "  ${G}✓${N} Fixed:                ${G}${FIXED}${N}"

    if $DRY_RUN; then
        echo -e "  ${Y}!${N} Would sync (dry-run): ${Y}${NEED_SYNC}${N}"
    fi

    echo -e "  ${R}✗${N} Fix failed:           ${R}${FIX_FAILED}${N}"
    echo -e "  ${R}✗${N} Broken:               ${R}${BROKEN}${N}"
    echo -e "  ${C}→${N} Skipped:              ${C}${SKIPPED}${N}"
    echo ""

    if [[ $FIXED -gt 0 ]]; then
        echo -e "  ${G}✓ ปุ่ม Login ใน WP Toolkit ใช้ได้แล้วสำหรับ ${FIXED} sites${N}"
        echo -e "  ${G}  (WP Toolkit สร้าง random password ให้แต่ละ site)${N}"
        echo -e "  ${G}  กดปุ่ม Login ได้เลย ไม่ต้องใส่ password${N}"
        echo ""
    fi

    if $DRY_RUN && [[ $NEED_SYNC -gt 0 ]]; then
        echo -e "  ${Y}→ มี ${NEED_SYNC} site ที่ต้อง sync${N}"
        echo -e "  ${Y}  รัน: ${SCRIPT_NAME} fix (ไม่ใส่ --dry-run)${N}"
        echo ""
    fi

    if [[ $FIX_FAILED -gt 0 ]]; then
        echo -e "  ${R}! มี ${FIX_FAILED} site ที่ fix ไม่สำเร็จ${N}"
        echo -e "  ${R}  ดูรายละเอียดใน report file${N}"
        echo ""
    fi

    echo -e "  Report: ${B}${REPORT_FILE}${N}"
    echo -e "  Log:    ${B}${LOG_FILE}${N}"
    echo ""
}

# ==============================================================================
# Parse Arguments
# ==============================================================================
COMMAND="${1:-}"
[[ -z "$COMMAND" || "$COMMAND" == "--help" || "$COMMAND" == "-h" ]] && usage
shift || true

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run)    DRY_RUN=true; shift ;;
        --yes)        AUTO_YES=true; shift ;;
        --user)       FILTER_USER="$2"; shift 2 ;;
        --help|-h)    usage ;;
        *)            echo -e "${R}Unknown: $1${N}"; exit 1 ;;
    esac
done

# ==============================================================================
# Main
# ==============================================================================
case "$COMMAND" in
    setup-cron)   check_root; cmd_setup_cron ;;
    remove-cron)  check_root; cmd_remove_cron ;;
    check)        check_requirements; cmd_check ;;
    fix)          check_requirements; cmd_fix ;;
    *)            echo -e "${R}Unknown command: ${COMMAND}${N}"; usage ;;
esac
