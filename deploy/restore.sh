#!/usr/bin/env bash
# Khôi phục POSCS từ bản sao của deploy/backup.sh (Task 11.4). Chạy trên máy
# chủ bằng root.
#
# Khôi phục THỬ (mặc định, không đụng dữ liệu thật):
#
#   sudo deploy/restore.sh <poscs_db_....sql.gz> [--uploads <uploads_....tar.gz>]
#
#   - Xoá rồi tạo lại CSDL poscs_restore_check, nạp bản sao vào đó, in số dòng
#     từng bảng cạnh poscs_db. Xem xong muốn xoá CSDL thử thì:
#       docker compose -f deploy/compose.yaml exec mysql \
#         sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "DROP DATABASE poscs_restore_check"'
#   - Có --uploads thì bung ra BACKUP_DIR/restore-check/uploads (xoá bản bung
#     lần trước), đếm số file cạnh thư mục uploads thật.
#   - Không đụng poscs_db, uploads thật, hay Tomcat.
#
# GHI ĐÈ dữ liệu thật (chỉ khi dữ liệu hỏng, ví dụ migration làm hỏng dữ
# liệu; mọi thứ nhập sau lúc chụp bản sao sẽ mất, báo chi nhánh trước):
#
#   sudo deploy/restore.sh <poscs_db_....sql.gz> [--uploads <uploads_....tar.gz>] --into poscs_db --yes
#
#   1. Kiểm file bản sao (như khôi phục thử) trước khi đụng gì.
#   2. Dừng container tomcat nếu đang chạy, để không ai ghi vào CSDL trong lúc
#      chụp và khôi phục (ai đang đăng nhập sẽ phải đăng nhập lại).
#   3. Chạy deploy/backup.sh: chụp hiện trạng để quay lại được. backup.sh lỗi
#      thì dừng, không ghi đè gì, bật lại tomcat. Riêng khi poscs_db chưa có
#      bảng nào (máy chủ mới dựng, hoặc lần khôi phục trước hỏng ngay từ đầu)
#      thì bỏ qua bước này: không có gì để chụp.
#   4. Xoá và tạo lại poscs_db, nạp bản sao. Quyền của tài khoản app gắn với
#      tên CSDL nên vẫn còn sau khi tạo lại.
#   5. Có --uploads: bung bản nén ra chỗ tạm, đổi tên thư mục uploads hiện tại
#      thành uploads.before-restore-<giờ> (giữ lại, kiểm xong tự xoá) rồi đưa
#      bản bung vào thay.
#   6. Bản sao cũ hơn code đang checkout (deploy/db/migrate.sh --status còn
#      file chờ áp) thì KHÔNG bật lại tomcat: code mới chạy trên CSDL cũ thì
#      thao tác lưu hỏng. Chạy migrate.sh (hoặc checkout đúng tag của bản sao)
#      rồi tự bật: docker compose -f deploy/compose.yaml start tomcat.
#      Ngược lại bật lại tomcat nếu lúc đầu nó đang chạy.
#   Lỗi ở bước 4, 5 thì tomcat vẫn để dừng; script in tên bản chụp ở bước 3
#   để khôi phục lại.
#
# Chỉ nhận dump một CSDL như backup.sh tạo: dump có USE, CREATE DATABASE hay
# DROP DATABASE thì từ chối, vì nó sẽ ghi vào CSDL khác với CSDL đích.
#
# BACKUP_DIR (mặc định /var/backups/poscs) và POSCS_DATA_DIR lấy như
# deploy/backup.sh. Mật khẩu root của MySQL lấy từ biến có sẵn trong
# container mysql, như deploy/db/migrate.sh.
#
# Báo cáo (số dòng từng bảng) ra stdout, thông báo tiến độ ra stderr.
# Cần bash 4.4 trở lên, gzip, tar (GNU) và docker compose.
# Mã thoát: 0 xong, 1 có lỗi (kể cả file bản sao hỏng), 2 gọi sai cách.

set -uo pipefail
umask 077

readonly LIVE_DB="poscs_db"
readonly CHECK_DB="poscs_restore_check"
readonly DEFAULT_BACKUP_DIR="/var/backups/poscs"
readonly DEFAULT_DATA_DIR="/srv/poscs"
readonly VN_TZ="ICT-7"
readonly TABLE_PATTERN='^[A-Za-z0-9_]+$'

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
compose_file="$script_dir/compose.yaml"
env_file="$script_dir/.env"
backup_script="$script_dir/backup.sh"
migrate_script="$script_dir/db/migrate.sh"

dump_file=""
uploads_archive=""
target="$CHECK_DB"
confirmed=0

# Trạng thái cho on_exit.
work_files=()
stage_dir=""
tomcat_was_running=0
tomcat_stopped=0
live_touched=0
completed=0
safety_db=""
safety_uploads=""

usage() {
    echo "Cach dung: sudo $0 <ban CSDL .sql.gz> [--uploads <ban uploads .tar.gz>] [--into $LIVE_DB --yes]" >&2
}

note() {
    echo "restore.sh: $*" >&2
}

die() {
    note "LOI: $*"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --uploads | --into)
            if [[ $# -lt 2 || -z "$2" ]]; then
                note "$1 thieu gia tri."
                usage
                exit 2
            fi
            if [[ "$1" == --uploads ]]; then
                uploads_archive="$2"
            else
                target="$2"
            fi
            shift
            ;;
        --yes)
            confirmed=1
            ;;
        -h | --help)
            usage
            exit 0
            ;;
        -*)
            note "tham so la: $1"
            usage
            exit 2
            ;;
        *)
            if [[ -n "$dump_file" ]]; then
                note "chi nhan mot file CSDL (thua: $1)."
                usage
                exit 2
            fi
            dump_file="$1"
            ;;
    esac
    shift
done

if [[ -z "$dump_file" ]]; then
    note "thieu file ban sao CSDL."
    usage
    exit 2
fi
case "$target" in
    "$CHECK_DB")
        if [[ $confirmed -eq 1 ]]; then
            note "--yes chi dung cung --into $LIVE_DB."
            usage
            exit 2
        fi
        ;;
    "$LIVE_DB")
        if [[ $confirmed -ne 1 ]]; then
            note "--into $LIVE_DB GHI DE du lieu that: moi thu nhap sau luc chup ban sao se mat."
            note "Chac chan thi chay lai kem --yes. Muon khoi phuc thu thi bo --into."
            exit 2
        fi
        ;;
    *)
        note "--into chi nhan $CHECK_DB (mac dinh) hoac $LIVE_DB, khong nhan '$target'."
        usage
        exit 2
        ;;
esac

trim() {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

# Cùng cách với deploy/backup.sh: biến môi trường, deploy/.env, mặc định.
resolve_data_dir() {
    local value="${POSCS_DATA_DIR:-}" line found=""
    if [[ -z "$value" && -f "$env_file" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            line="${line%$'\r'}"
            if [[ "$line" =~ ^[[:space:]]*POSCS_DATA_DIR[[:space:]]*=(.*)$ ]]; then
                found="${BASH_REMATCH[1]}"
            fi
        done <"$env_file"
        found="$(trim "$found")"
        if [[ "$found" =~ ^\"(.*)\"$ || "$found" =~ ^\'(.*)\'$ ]]; then
            found="${BASH_REMATCH[1]}"
        else
            found="$(trim "${found%%[[:space:]]#*}")"
        fi
        value="$found"
    fi
    printf '%s' "${value:-$DEFAULT_DATA_DIR}"
}

# --- Gọi mysql trong container ----------------------------------------------
read -r -d '' mysql_in_container <<'EOS' || true
set -euo pipefail
password="${MYSQL_ROOT_PASSWORD:?Container mysql khong co bien MYSQL_ROOT_PASSWORD}"
password="${password//\\/\\\\}"
password="${password//\"/\\\"}"
exec mysql --defaults-extra-file=<(printf '[client]\npassword="%s"\n' "$password") \
    -uroot --default-character-set=utf8mb4 "$@"
EOS

compose() {
    docker compose -f "$compose_file" "$@"
}

# mysql_root <tham số mysql...>: SQL đọc từ stdin của hàm.
mysql_root() {
    compose exec -T mysql bash -c "$mysql_in_container" mysql-root "$@"
}

query() {
    mysql_root -N -B -e "$1" </dev/null
}

# In "bảng<TAB>số dòng" cho mọi bảng của CSDL $1.
table_counts() {
    local list table sql=""
    list="$(query "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$1' ORDER BY TABLE_NAME")" \
        || return 1
    while IFS= read -r table; do
        table="${table%$'\r'}"
        [[ "$table" =~ $TABLE_PATTERN ]] || continue
        sql+="${sql:+ UNION ALL }SELECT '$table', COUNT(*) FROM \`$1\`.\`$table\`"
    done <<<"$list"
    [[ -z "$sql" ]] || query "$sql"
}

# Xoá, tạo lại CSDL $1 rồi nạp file dump nén $2. Cùng bảng mã với
# deploy/mysql/init/01-app-user.sh.
load_dump() {
    query "DROP DATABASE IF EXISTS \`$1\`;
           CREATE DATABASE \`$1\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci" || return 1
    gzip -dc -- "$2" | mysql_root "$1"
}

on_exit() {
    local code=$?
    trap - EXIT
    local file
    for file in "${work_files[@]}"; do
        rm -f -- "$file"
    done
    if [[ -n "$stage_dir" && -d "$stage_dir" ]]; then
        rm -rf -- "$stage_dir"
    fi
    if [[ $completed -eq 0 && $tomcat_stopped -eq 1 ]]; then
        if [[ $live_touched -eq 0 ]]; then
            note "chua ghi de gi; bat lai tomcat..."
            compose start tomcat >/dev/null || note "KHONG bat lai duoc tomcat: docker compose -f deploy/compose.yaml start tomcat"
        else
            note "tomcat VAN DUNG vi du lieu co the dang do dang."
            if [[ -n "$safety_db" ]]; then
                note "Ban chup ngay truoc khi ghi de: $safety_db"
                note "                                  $safety_uploads"
                note "Quay ve hien trang cu: sudo $0 $safety_db --uploads $safety_uploads --into $LIVE_DB --yes"
            else
                note "Sua loi tren roi chay lai dung lenh nay."
            fi
        fi
    fi
    exit "$code"
}
trap on_exit EXIT
trap 'exit 1' INT TERM HUP

# --- 1. Kiểm môi trường và file bản sao --------------------------------------
[[ "$(id -u)" == 0 ]] || die "phai chay bang root: sudo $0 ..."
for required in "$compose_file" "$backup_script" "$migrate_script"; do
    [[ -f "$required" ]] || die "khong thay $required"
done
docker compose version >/dev/null 2>&1 || die "khong chay duoc 'docker compose'."

data_dir="$(resolve_data_dir)"
data_dir="${data_dir%/}"
[[ "$data_dir" == /?* ]] || die "POSCS_DATA_DIR phai la duong dan tuyet doi: '$data_dir'"
backup_dir="${BACKUP_DIR:-$DEFAULT_BACKUP_DIR}"
while [[ "$backup_dir" == ?*/ ]]; do
    backup_dir="${backup_dir%/}"
done
[[ "$backup_dir" == /?* ]] || die "BACKUP_DIR phai la duong dan tuyet doi, khong phai /: '$backup_dir'"

[[ -f "$dump_file" && -r "$dump_file" ]] || die "khong doc duoc file $dump_file"
note "kiem file $dump_file..."
gzip -t -- "$dump_file" 2>/dev/null || die "$dump_file khong phai file gzip nguyen ven."
# In số bảng; mã 3 = có lệnh chọn/tạo/xoá CSDL, mã 4 = dump dừng giữa chừng.
expected_tables="$(gzip -dc -- "$dump_file" | awk '
    /^CREATE TABLE / { tables++ }
    { line = toupper($0) }
    line ~ /^[ \t]*(USE[ \t`]|CREATE[ \t]+DATABASE|DROP[ \t]+DATABASE)/ { bad = 1 }
    { last = $0 }
    END {
        if (bad) exit 3
        if (last !~ /^-- Dump completed/) exit 4
        print tables + 0
    }')"
case $? in
    0) ;;
    3) die "$dump_file co lenh USE / CREATE DATABASE / DROP DATABASE: no se ghi vao CSDL khac, khong nap." ;;
    4) die "$dump_file khong ket thuc bang dong '-- Dump completed' (mysqldump dung giua chung)." ;;
    *) die "khong doc het duoc $dump_file." ;;
esac
[[ "$expected_tables" -gt 0 ]] || die "$dump_file khong co bang nao."

if [[ -n "$uploads_archive" ]]; then
    [[ -f "$uploads_archive" && -r "$uploads_archive" ]] || die "khong doc duoc file $uploads_archive"
    note "kiem file $uploads_archive..."
    entries="$(tar -tzf "$uploads_archive")" || die "$uploads_archive khong doc duoc bang tar."
    # Mọi mục phải nằm trong uploads/ và không có "..": bung ra không lọt ra
    # ngoài thư mục đích.
    if grep -qvE '^uploads(/|$)' <<<"$entries" || grep -qE '(^|/)\.\.(/|$)' <<<"$entries"; then
        die "$uploads_archive co muc nam ngoai uploads/: khong phai ban nen cua backup.sh."
    fi
fi

query "SELECT 1" >/dev/null \
    || die "khong ket noi duoc MySQL trong container (docker compose -f deploy/compose.yaml ps)."

stamp="$(TZ="$VN_TZ" date +%Y%m%d-%H%M%S)"

# --- 2a. Khôi phục thử -------------------------------------------------------
if [[ "$target" == "$CHECK_DB" ]]; then
    note "nap vao CSDL thu $CHECK_DB (xoa va tao lai)..."
    load_dump "$CHECK_DB" "$dump_file" || die "nap $dump_file vao $CHECK_DB bi loi (xem loi cua mysql ngay tren)."
    restored_counts="$(table_counts "$CHECK_DB")" || die "khong dem duoc so dong cua $CHECK_DB."
    live_counts="$(table_counts "$LIVE_DB")" || die "khong dem duoc so dong cua $LIVE_DB."

    declare -A restored=() live=()
    while IFS=$'\t' read -r table rows; do
        [[ -n "$table" ]] && restored["$table"]="${rows%$'\r'}"
    done <<<"$restored_counts"
    while IFS=$'\t' read -r table rows; do
        [[ -n "$table" ]] && live["$table"]="${rows%$'\r'}"
    done <<<"$live_counts"
    [[ ${#restored[@]} -eq $expected_tables ]] \
        || die "$CHECK_DB co ${#restored[@]} bang, ban sao co $expected_tables bang."

    echo "Da khoi phuc thu $dump_file vao $CHECK_DB: ${#restored[@]} bang."
    echo "So dong (poscs_db da chay tiep sau luc chup nen co the khac):"
    printf '  %-30s %12s %12s\n' "Bang" "Ban sao" "$LIVE_DB"
    while IFS= read -r table; do
        [[ -n "$table" ]] || continue
        printf '  %-30s %12s %12s\n' "$table" "${restored[$table]:--}" "${live[$table]:--}"
    done < <(printf '%s\n' "${!restored[@]}" "${!live[@]}" | LC_ALL=C sort -u)

    if [[ -n "$uploads_archive" ]]; then
        check_dir="$backup_dir/restore-check"
        mkdir -p -- "$backup_dir" || die "khong tao duoc $backup_dir"
        rm -rf -- "$check_dir"
        mkdir -- "$check_dir" || die "khong tao duoc $check_dir"
        tar -C "$check_dir" -xzf "$uploads_archive" || die "bung $uploads_archive bi loi."
        restored_files="$(find "$check_dir/uploads" -type f | wc -l)"
        live_files="-"
        [[ -d "$data_dir/uploads" ]] && live_files="$(find "$data_dir/uploads" -type f | wc -l)"
        echo "uploads: $restored_files file trong $check_dir/uploads, $live_files file trong $data_dir/uploads."
    fi
    note "khong dung gi toi $LIVE_DB, uploads that hay tomcat."
    completed=1
    exit 0
fi

# --- 2b. Ghi đè poscs_db -----------------------------------------------------
# Giữ bản sao nguồn bằng một liên kết cứng (hoặc bản chép) trong BACKUP_DIR:
# backup.sh ở bước dưới giữ 14 bản và có thể xoá đúng file đang khôi phục nếu
# đó là bản cũ nhất.
mkdir -p -- "$backup_dir" || die "khong tao duoc $backup_dir"
# keep_copy <file nguồn> <file giữ>: tên bắt đầu bằng dấu chấm, không khớp mẫu
# tên bản sao nên backup.sh không đếm hay xoá; on_exit xoá khi xong.
keep_copy() {
    work_files+=("$2")
    ln -- "$1" "$2" 2>/dev/null || cp -- "$1" "$2"
}
dump_source="$backup_dir/.restore-source-$$.sql.gz"
keep_copy "$dump_file" "$dump_source" || die "khong giu duoc ban sao cua $dump_file"
uploads_source=""
if [[ -n "$uploads_archive" ]]; then
    uploads_source="$backup_dir/.restore-source-$$.tar.gz"
    keep_copy "$uploads_archive" "$uploads_source" || die "khong giu duoc ban sao cua $uploads_archive"
fi

if [[ -n "$(compose ps --status running --quiet tomcat 2>/dev/null)" ]]; then
    tomcat_was_running=1
    note "dung tomcat de khong ai ghi vao CSDL trong luc khoi phuc..."
    # Đặt cờ trước: bị ngắt giữa lúc dừng thì on_exit vẫn bật lại.
    tomcat_stopped=1
    compose stop tomcat >/dev/null || die "khong dung duoc tomcat."
fi

live_tables="$(query "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$LIVE_DB'")" \
    || die "khong dem duoc so bang cua $LIVE_DB: khong ghi de gi ca."
if [[ "${live_tables%$'\r'}" == 0 ]]; then
    # Máy chủ mới dựng, hoặc lần khôi phục trước hỏng ngay từ đầu: không có gì
    # để chụp, và backup.sh từ chối chụp một CSDL rỗng.
    note "$LIVE_DB dang khong co bang nao: bo qua buoc chup hien trang."
else
    note "chup hien trang truoc khi ghi de (backup.sh)..."
    safety_output="$(POSCS_DATA_DIR="$data_dir" BACKUP_DIR="$backup_dir" bash "$backup_script")" \
        || die "backup.sh bi loi: khong ghi de gi ca."
    safety_db="$(sed -n 1p <<<"$safety_output")"
    safety_uploads="$(sed -n 2p <<<"$safety_output")"
    [[ -f "$safety_db" && -f "$safety_uploads" ]] \
        || die "backup.sh khong in ra hai file ban chup: khong ghi de gi ca."
fi

note "xoa, tao lai $LIVE_DB va nap $dump_file..."
live_touched=1
load_dump "$LIVE_DB" "$dump_source" || die "nap $dump_file vao $LIVE_DB bi loi (xem loi cua mysql ngay tren)."
restored_counts="$(table_counts "$LIVE_DB")" || die "khong dem duoc so dong cua $LIVE_DB."
restored_tables="$(grep -c . <<<"$restored_counts")"
[[ "$restored_tables" -eq $expected_tables ]] \
    || die "$LIVE_DB co $restored_tables bang, ban sao co $expected_tables bang."

if [[ -n "$uploads_source" ]]; then
    note "thay thu muc $data_dir/uploads bang ban trong $uploads_archive..."
    stage_dir="$data_dir/.uploads-restore-$stamp"
    mkdir -- "$stage_dir" || die "khong tao duoc $stage_dir"
    tar -C "$stage_dir" -xzf "$uploads_source" || die "bung $uploads_archive bi loi; uploads that chua doi."
    [[ -d "$stage_dir/uploads" ]] || die "$uploads_archive khong co thu muc uploads/; uploads that chua doi."
    old_uploads=""
    if [[ -e "$data_dir/uploads" ]]; then
        old_uploads="$data_dir/uploads.before-restore-$stamp"
        mv -- "$data_dir/uploads" "$old_uploads" || die "khong doi ten duoc $data_dir/uploads"
    fi
    mv -- "$stage_dir/uploads" "$data_dir/uploads" \
        || die "khong dua duoc ban bung vao $data_dir/uploads (thu muc cu nam o ${old_uploads:-dau ca})."
    [[ -n "$old_uploads" ]] && note "thu muc uploads cu giu o $old_uploads: kiem xong thi tu xoa."
fi

echo "Da khoi phuc $dump_file vao $LIVE_DB: $restored_tables bang."
echo "So dong:"
while IFS=$'\t' read -r table rows; do
    [[ -n "$table" ]] && printf '  %-30s %12s\n' "$table" "${rows%$'\r'}"
done <<<"$restored_counts"
[[ -n "$uploads_source" ]] && echo "uploads: $(find "$data_dir/uploads" -type f | wc -l) file trong $data_dir/uploads."
if [[ -n "$safety_db" ]]; then
    echo "Ban chup ngay truoc khi ghi de: $safety_db"
    echo "                                $safety_uploads"
else
    echo "Khong co ban chup truoc khi ghi de: luc dau $LIVE_DB khong co bang nao."
fi
completed=1

# --- 3. Bật lại tomcat nếu CSDL khớp code ------------------------------------
if ! pending="$(bash "$migrate_script" --status 2>/dev/null)"; then
    note "CANH BAO: khong chay duoc deploy/db/migrate.sh --status; tomcat de DUNG."
    note "Tu kiem: deploy/db/migrate.sh --status, roi docker compose -f deploy/compose.yaml start tomcat"
elif [[ -n "$pending" ]]; then
    note "CANH BAO: ban sao cu hon code dang checkout, con file migration cho ap:"
    while IFS= read -r name; do
        note "  $name"
    done <<<"$pending"
    note "tomcat de DUNG. Chay deploy/db/migrate.sh (hoac checkout dung tag cua ban sao) roi:"
    note "  docker compose -f deploy/compose.yaml start tomcat"
elif [[ $tomcat_was_running -eq 1 ]]; then
    note "bat lai tomcat..."
    compose start tomcat >/dev/null || die "khoi phuc xong nhung khong bat lai duoc tomcat: docker compose -f deploy/compose.yaml start tomcat"
    note "xong. Chay deploy/smoke.sh https://<ten mien> de kiem lai."
else
    note "xong. Luc dau tomcat khong chay nen script khong bat len."
fi
exit 0
