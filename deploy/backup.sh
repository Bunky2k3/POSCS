#!/usr/bin/env bash
# Sao lưu POSCS (Task 11.4): CSDL poscs_db và thư mục file tải lên. Chạy trên
# máy chủ bằng root:
#
#   sudo deploy/backup.sh
#   sudo BACKUP_DIR=/duong/dan/khac deploy/backup.sh
#
# Cron chạy lúc 02:00 hằng ngày (deploy/cron/poscs). Người vận hành chạy tay
# trước mỗi lần cập nhật phiên bản; deploy/restore.sh tự chạy trước khi ghi
# đè poscs_db.
#
# Mỗi lần chạy tạo hai file trong BACKUP_DIR (mặc định /var/backups/poscs),
# cùng một mốc giờ Việt Nam (+07):
#   poscs_db_YYYYMMDD-HHMMSS.sql.gz   mysqldump của poscs_db, nén gzip
#   uploads_YYYYMMDD-HHMMSS.tar.gz    thư mục uploads/ dưới POSCS_DATA_DIR
# Thư mục chỉ root vào được (700), file chỉ root đọc được (600): trong đó là
# dữ liệu khách hàng và hợp đồng thật. KHÔNG đưa vào git, không gửi đi đâu.
#
# Giữ 14 bản mới nhất mỗi loại. Bản cũ chỉ bị xoá khi CẢ HAI file của lần
# này đã ghi xong và đọc lại được (dump phải kết thúc bằng dòng
# "-- Dump completed" của mysqldump). Lỗi ở bước nào thì xoá file dở của lần
# này, không đụng bản cũ, thoát mã 1.
#
# Dump chạy bằng mysqldump TRONG container mysql, tài khoản root của MySQL với
# mật khẩu lấy từ biến MYSQL_ROOT_PASSWORD có sẵn trong container (như
# deploy/db/migrate.sh), rồi chảy ra máy chủ qua stdout và được nén ở đây.
# --single-transaction: mọi bảng đều InnoDB nên bản chụp nhất quán mà không
# khoá bảng, người dùng vẫn làm việc được trong lúc sao lưu (NFR-18). Chỉ ghi
# tên poscs_db (không --databases) nên dump không có CREATE DATABASE hay USE:
# deploy/restore.sh nạp được vào CSDL khác để thử.
#
# Phải chạy bằng root: file trong uploads/ do Tomcat (chạy bằng root trong
# container) ghi với quyền 640, và chỉ root ghi được vào /var/backups.
#
# POSCS_DATA_DIR lấy theo cùng thứ tự với compose: biến môi trường, rồi dòng
# POSCS_DATA_DIR= trong deploy/.env, cuối cùng /srv/poscs.
#
# stdout: đúng hai dòng, đường dẫn file CSDL rồi file uploads vừa tạo
# (deploy/restore.sh đọc hai dòng này). Mọi thông báo khác ra stderr.
#
# Cần bash 4.4 trở lên, gzip, tar (GNU), flock, stat (GNU) và docker compose.
# Mã thoát: 0 xong, 1 có lỗi, 2 gọi sai cách.

set -uo pipefail
# File và thư mục tạo ra chỉ chủ sở hữu đọc ghi được.
umask 077

readonly DB_NAME="poscs_db"
readonly KEEP=14
readonly DEFAULT_BACKUP_DIR="/var/backups/poscs"
readonly DEFAULT_DATA_DIR="/srv/poscs"
# Giờ Việt Nam viết theo kiểu POSIX (UTC+7, không có giờ mùa hè): đúng cả khi
# máy chủ để múi giờ UTC hay thiếu gói tzdata.
readonly VN_TZ="ICT-7"
readonly DB_FILE_PATTERN='^poscs_db_[0-9]{8}-[0-9]{6}\.sql\.gz$'
readonly UPLOADS_FILE_PATTERN='^uploads_[0-9]{8}-[0-9]{6}\.tar\.gz$'

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
compose_file="$script_dir/compose.yaml"
env_file="$script_dir/.env"

db_tmp=""
uploads_tmp=""

usage() {
    echo "Cach dung: sudo [BACKUP_DIR=<thu muc>] $0" >&2
}

note() {
    echo "backup.sh: $*" >&2
}

die() {
    note "LOI: $*"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h | --help)
            usage
            exit 0
            ;;
        *)
            note "tham so la: $1"
            usage
            exit 2
            ;;
    esac
done

# Bỏ khoảng trắng hai đầu.
trim() {
    local value="$1"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

# Thư mục dữ liệu, cùng thứ tự compose dùng cho ${POSCS_DATA_DIR:-/srv/poscs}:
# biến môi trường (rỗng coi như không có), deploy/.env (dòng cuối thắng),
# mặc định.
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
            # Giá trị không nằm trong dấu nháy: " #..." phía sau là chú thích.
            found="$(trim "${found%%[[:space:]]#*}")"
        fi
        value="$found"
    fi
    printf '%s' "${value:-$DEFAULT_DATA_DIR}"
}

on_exit() {
    local code=$?
    trap - EXIT
    [[ -n "$db_tmp" ]] && rm -f -- "$db_tmp"
    [[ -n "$uploads_tmp" ]] && rm -f -- "$uploads_tmp"
    exit "$code"
}
trap on_exit EXIT
trap 'exit 1' INT TERM HUP

# --- Kiểm trước khi làm gì ---------------------------------------------------
[[ "$(id -u)" == 0 ]] || die "phai chay bang root: sudo $0"
[[ -f "$compose_file" ]] || die "khong thay $compose_file"
docker compose version >/dev/null 2>&1 || die "khong chay duoc 'docker compose'."

data_dir="$(resolve_data_dir)"
data_dir="${data_dir%/}"
[[ "$data_dir" == /?* ]] || die "POSCS_DATA_DIR phai la duong dan tuyet doi: '$data_dir'"
[[ -d "$data_dir/uploads" ]] \
    || die "khong thay thu muc $data_dir/uploads (container tomcat tao no o lan chay dau; kiem POSCS_DATA_DIR)."

backup_dir="${BACKUP_DIR:-$DEFAULT_BACKUP_DIR}"
while [[ "$backup_dir" == ?*/ ]]; do
    backup_dir="${backup_dir%/}"
done
[[ "$backup_dir" == /?* ]] || die "BACKUP_DIR phai la duong dan tuyet doi, khong phai /: '$backup_dir'"
if [[ ! -d "$backup_dir" ]]; then
    mkdir -p -- "$backup_dir" || die "khong tao duoc thu muc $backup_dir"
    note "da tao thu muc $backup_dir (chi root vao duoc)."
fi
# Thư mục có sẵn phải của root và không ai khác vào được: script không tự đổi
# quyền một thư mục người khác đã tạo.
read -r dir_owner dir_mode < <(stat -c '%u %a' -- "$backup_dir") \
    || die "khong doc duoc quyen cua $backup_dir"
if [[ "$dir_owner" != 0 ]] || (( 8#$dir_mode & 8#077 )); then
    die "$backup_dir phai thuoc root va chi root vao duoc (dang: chu uid $dir_owner, quyen $dir_mode). Sua: chown root:root $backup_dir && chmod 700 $backup_dir"
fi

# Cron và người vận hành có thể chạy cùng lúc: chỉ một lần sao lưu một lúc.
exec 9>>"$backup_dir/.backup.lock" || die "khong mo duoc file khoa $backup_dir/.backup.lock"
flock -n 9 || die "dang co mot lan sao luu khac chay (khoa $backup_dir/.backup.lock)."

stamp="$(TZ="$VN_TZ" date +%Y%m%d-%H%M%S)"
db_file="$backup_dir/poscs_db_$stamp.sql.gz"
uploads_file="$backup_dir/uploads_$stamp.tar.gz"
for target in "$db_file" "$uploads_file"; do
    [[ ! -e "$target" ]] || die "da co $target (vua sao luu trong cung giay nay?). Cho mot giay roi chay lai."
done
# Tên tạm bắt đầu bằng dấu chấm: không khớp mẫu tên bản sao, không bị tính
# vào 14 bản hay bị restore.sh nhận nhầm.
db_tmp="$backup_dir/.poscs_db_$stamp.sql.gz.partial"
uploads_tmp="$backup_dir/.uploads_$stamp.tar.gz.partial"

# --- 1. CSDL -----------------------------------------------------------------
# Mật khẩu root đưa qua file tuỳ chọn tạm trong bộ nhớ (process substitution),
# cùng cách với deploy/db/migrate.sh: thoát \ trước rồi ".
read -r -d '' dump_in_container <<'EOS' || true
set -euo pipefail
password="${MYSQL_ROOT_PASSWORD:?Container mysql khong co bien MYSQL_ROOT_PASSWORD}"
password="${password//\\/\\\\}"
password="${password//\"/\\\"}"
exec mysqldump --defaults-extra-file=<(printf '[client]\npassword="%s"\n' "$password") -uroot \
    --single-transaction --routines --triggers --set-gtid-purged=OFF \
    --default-character-set=utf8mb4 "$1"
EOS

note "dang dump $DB_NAME..."
docker compose -f "$compose_file" exec -T mysql bash -c "$dump_in_container" dump "$DB_NAME" </dev/null \
    | gzip -c >"$db_tmp" \
    || die "dump $DB_NAME bi loi (xem loi ngay tren; container mysql dang chay chua?). Khong xoa ban cu nao."

# Đọc lại: gzip nguyên vẹn, có ít nhất một bảng, và mysqldump đã chạy tới cuối.
gzip -t "$db_tmp" 2>/dev/null || die "file dump nen bi hong. Khong xoa ban cu nao."
table_count="$(gzip -dc "$db_tmp" | awk '
    /^CREATE TABLE / { tables++ }
    { last = $0 }
    END {
        if (last !~ /^-- Dump completed/) exit 1
        print tables + 0
    }')" || die "dump khong ket thuc bang dong '-- Dump completed' (mysqldump dung giua chung). Khong xoa ban cu nao."
[[ "$table_count" -gt 0 ]] || die "dump khong co bang nao: $DB_NAME rong? Khong xoa ban cu nao."

# --- 2. Thư mục uploads -----------------------------------------------------
note "dang nen $data_dir/uploads..."
tar_status=0
tar -C "$data_dir" -czf "$uploads_tmp" uploads || tar_status=$?
# GNU tar khi tạo bản nén: mã 1 nghĩa là có file đổi trong lúc đọc (người dùng
# đang tải lên), bản nén vẫn đọc được; file đó lấy ở bản sao lần sau.
if [[ $tar_status -eq 1 ]]; then
    note "co file trong uploads/ doi trong luc nen (xem canh bao cua tar ngay tren); ban nen van dung duoc."
elif [[ $tar_status -ne 0 ]]; then
    die "nen $data_dir/uploads bi loi (ma $tar_status). Khong xoa ban cu nao."
fi
tar -tzf "$uploads_tmp" >/dev/null || die "doc lai ban nen uploads bi loi. Khong xoa ban cu nao."

# --- 3. Đặt tên thật cho cả hai, rồi mới xoá bản cũ --------------------------
mv -- "$db_tmp" "$db_file" || die "khong doi ten duoc $db_tmp"
db_tmp=""
if ! mv -- "$uploads_tmp" "$uploads_file"; then
    # Bản CSDL đã đặt tên thật vẫn giữ: nó đã đọc lại được.
    die "khong doi ten duoc $uploads_tmp. Ban CSDL $db_file van giu; khong xoa ban cu nao."
fi
uploads_tmp=""

note "da tao $db_file ($(du -h -- "$db_file" | cut -f1), $table_count bang)"
note "da tao $uploads_file ($(du -h -- "$uploads_file" | cut -f1))"

# Giữ KEEP bản mới nhất có tên khớp mẫu $1. Tên chứa mốc giờ nên sắp theo tên
# là sắp theo thời gian.
prune() {
    local pattern="$1" path name failed=0
    local -a names=()
    shopt -s nullglob
    for path in "$backup_dir"/*; do
        name="${path##*/}"
        [[ -f "$path" && "$name" =~ $pattern ]] && names+=("$name")
    done
    shopt -u nullglob
    (( ${#names[@]} > KEEP )) || return 0
    mapfile -t names < <(printf '%s\n' "${names[@]}" | LC_ALL=C sort -r)
    for name in "${names[@]:KEEP}"; do
        if rm -f -- "$backup_dir/$name"; then
            note "da xoa ban cu: $name"
        else
            note "KHONG xoa duoc ban cu: $name"
            failed=1
        fi
    done
    return "$failed"
}

prune_failed=0
prune "$DB_FILE_PATTERN" || prune_failed=1
prune "$UPLOADS_FILE_PATTERN" || prune_failed=1

printf '%s\n%s\n' "$db_file" "$uploads_file"

if [[ $prune_failed -ne 0 ]]; then
    die "sao luu xong nhung khong xoa duoc mot so ban cu (xem tren); thu muc se day dan."
fi
note "xong. Giu $KEEP ban moi nhat moi loai trong $backup_dir."
exit 0
