#!/usr/bin/env bash
# Áp các file migration còn thiếu lên CSDL poscs_db của bộ Docker Compose, có
# ghi sổ vào bảng schema_migrations (Task 11.2). Chạy trên máy chủ, trong thư
# mục repo, SAU KHI ĐÃ SAO LƯU và TRƯỚC khi đưa code mới lên:
#
#   deploy/db/migrate.sh              áp mọi file chưa có trong sổ
#   deploy/db/migrate.sh --status     chỉ liệt kê file sẽ áp, không chạy gì
#   deploy/db/migrate.sh --baseline   ghi mọi file hiện có vào sổ, không chạy
#   deploy/db/migrate.sh --dir <thư mục>   đọc file ở thư mục khác
#                                          (mặc định db/migrations của repo)
#
# Script gọi mysql trong container "mysql" bằng root: tài khoản app chỉ có
# quyền đọc ghi dữ liệu, không đổi được cấu trúc (deploy/mysql/init/
# 01-app-user.sh). Mật khẩu root lấy từ biến MYSQL_ROOT_PASSWORD đã có sẵn
# trong container, không đi qua máy chủ và không nằm trên dòng lệnh.
#
# Quy tắc chọn file:
#   - Chỉ nhận tên dạng V<số>__<mô tả>__<tác giả>.sql. File mẫu
#     "V{version}__{change_description}__{github_username}.sql" được bỏ qua.
#     File .sql khác sai tên thì script dừng, không áp gì: một migration đặt
#     sai tên mà bị lặng lẽ bỏ qua thì code mới chạy trên cấu trúc cũ.
#   - Sắp theo SỐ sau chữ V (V10 đứng sau V9).
#   - Bỏ file đã có trong sổ (version = tên file bỏ đuôi .sql).
#   - Bỏ file có dòng đầu "-- poscs:demo-only" (chỉ gieo dữ liệu mẫu hoặc
#     test): in tên, không chạy, không ghi sổ.
#
# Mỗi file tự INSERT vào schema_migrations ở đầu (db/migrations/README.md).
# Áp xong mà sổ thiếu dòng của file thì script ghi thêm. File lỗi giữa chừng
# thì script xoá dòng sổ của file đó, dừng ngay và không áp file sau.
#
# LƯU Ý: MySQL tự commit mọi lệnh đổi cấu trúc (ALTER, CREATE, DROP), nên file
# lỗi giữa chừng có thể đã đổi một phần cấu trúc. Script không tự sửa SQL và
# không hoàn tác: xem lỗi, chữa tay (hoặc khôi phục bản sao lưu) rồi chạy lại.
#
# --baseline dùng cho CSDL vừa dựng từ db/schema.sql: file đó tạo đủ cấu trúc
# và bảng sổ nhưng không ghi dòng sổ nào. File "-- poscs:demo-only" không được
# ghi sổ kể cả ở --baseline.
#
# --status in ra stdout mỗi dòng một tên file sẽ áp (rỗng là không còn gì);
# mọi thông báo khác ra stderr.
#
# Cần bash 4.4 trở lên và quyền chạy docker compose.
# Mã thoát: 0 xong, 1 có lỗi, 2 gọi sai cách.

set -uo pipefail

readonly DB_NAME="poscs_db"
readonly DEMO_MARKER="-- poscs:demo-only"
readonly SAMPLE_FILE="V{version}__{change_description}__{github_username}.sql"
# Tên file đi thẳng vào câu SQL (version), nên chỉ nhận chữ, số, gạch dưới,
# và thêm gạch nối ở phần tên tác giả (tên tài khoản GitHub).
readonly NAME_PATTERN='^V([0-9]+)__[A-Za-z0-9_]+__[A-Za-z0-9_-]+\.sql$'

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
compose_file="$script_dir/../compose.yaml"
migrations_dir="$script_dir/../../db/migrations"
mode="apply"

usage() {
    echo "Cach dung: $0 [--status | --baseline] [--dir <thu muc>]" >&2
}

note() {
    echo "migrate.sh: $*" >&2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --status | --baseline)
            if [[ "$mode" != "apply" ]]; then
                note "chi dung mot trong hai: --status, --baseline."
                usage
                exit 2
            fi
            mode="${1#--}"
            ;;
        --dir)
            if [[ $# -lt 2 || -z "$2" ]]; then
                note "--dir thieu ten thu muc."
                usage
                exit 2
            fi
            migrations_dir="$2"
            shift
            ;;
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
    shift
done

if [[ ! -d "$migrations_dir" ]]; then
    note "khong thay thu muc migration: $migrations_dir"
    exit 2
fi

# Chạy trong container mysql. Mật khẩu root đưa qua file tuỳ chọn tạm trong bộ
# nhớ (process substitution), cùng cách với deploy/mysql/init/01-app-user.sh:
# trình đọc file đó hiểu \\ là \ và \" là ", nên thoát \ trước rồi ".
# --defaults-extra-file phải là tham số đầu tiên của mysql.
read -r -d '' mysql_in_container <<'EOS' || true
set -euo pipefail
password="${MYSQL_ROOT_PASSWORD:?Container mysql khong co bien MYSQL_ROOT_PASSWORD}"
password="${password//\\/\\\\}"
password="${password//\"/\\\"}"
exec mysql --defaults-extra-file=<(printf '[client]\npassword="%s"\n' "$password") \
    -uroot --default-character-set=utf8mb4 "$@"
EOS

# mysql_root <tham số mysql...>: SQL đọc từ stdin của hàm.
mysql_root() {
    docker compose -f "$compose_file" exec -T mysql \
        bash -c "$mysql_in_container" mysql-root "$@"
}

# Chạy một câu SQL trên poscs_db, in kết quả dạng thô (không tiêu đề cột).
query() {
    mysql_root -N -B "$DB_NAME" -e "$1" </dev/null
}

# Dòng đầu của file, bỏ BOM, bỏ \r (file soạn trên Windows) và khoảng trắng cuối.
first_line() {
    local line=""
    IFS= read -r line <"$1" || true
    line="${line#$'\xef\xbb\xbf'}"
    line="${line%$'\r'}"
    line="${line%"${line##*[![:space:]]}"}"
    printf '%s' "$line"
}

# --- Thu thập file: tên hợp lệ, sắp theo số rồi theo tên -------------------
bad_names=()
keyed=()
shopt -s nullglob
for path in "$migrations_dir"/*.sql; do
    name="${path##*/}"
    [[ "$name" == "$SAMPLE_FILE" ]] && continue
    if [[ "$name" =~ $NAME_PATTERN ]]; then
        keyed+=("${BASH_REMATCH[1]}"$'\t'"$name")
    else
        bad_names+=("$name")
    fi
done
shopt -u nullglob

if [[ ${#bad_names[@]} -gt 0 ]]; then
    note "file .sql sai quy uoc ten V<so>__<mo ta>__<tac gia>.sql trong $migrations_dir:"
    for name in "${bad_names[@]}"; do
        note "  $name"
    done
    note "doi ten cho dung (db/migrations/README.md) roi chay lai. Chua ap file nao."
    exit 1
fi

files=()
if [[ ${#keyed[@]} -gt 0 ]]; then
    mapfile -t files < <(printf '%s\n' "${keyed[@]}" | LC_ALL=C sort -t $'\t' -k1,1n -k2,2 | cut -f2)
fi

# --- Đọc sổ -----------------------------------------------------------------
if ! applied_raw="$(query "SELECT version FROM schema_migrations")"; then
    note "khong doc duoc bang schema_migrations cua $DB_NAME."
    note "Kiem: container mysql dang chay chua (docker compose -f deploy/compose.yaml ps),"
    note "va CSDL da khoi tao chua (bang schema_migrations do db/schema.sql tao)."
    exit 1
fi
declare -A applied=()
while IFS= read -r version; do
    version="${version%$'\r'}"
    [[ -n "$version" ]] && applied["$version"]=1
done <<<"$applied_raw"

# --- Phân loại --------------------------------------------------------------
pending=()
skipped_demo=()
for name in "${files[@]}"; do
    version="${name%.sql}"
    if [[ -n "${applied[$version]:-}" ]]; then
        continue
    fi
    if [[ "$(first_line "$migrations_dir/$name")" == "$DEMO_MARKER" ]]; then
        skipped_demo+=("$name")
        continue
    fi
    pending+=("$name")
done

for name in "${skipped_demo[@]}"; do
    note "bo qua (du lieu mau, $DEMO_MARKER): $name"
done

if [[ "$mode" == "status" ]]; then
    for name in "${pending[@]}"; do
        printf '%s\n' "$name"
    done
    note "${#pending[@]} file se ap, ${#skipped_demo[@]} file du lieu mau bo qua."
    exit 0
fi

if [[ ${#pending[@]} -eq 0 ]]; then
    note "khong co file nao can ${mode/apply/ap}; so da du."
    exit 0
fi

# Ghi một dòng sổ; đã có thì thôi. $1 chỉ gồm ký tự của NAME_PATTERN.
record() {
    query "INSERT IGNORE INTO schema_migrations (version) VALUES ('$1')"
}

if [[ "$mode" == "baseline" ]]; then
    for name in "${pending[@]}"; do
        if ! record "${name%.sql}"; then
            note "LOI: khong ghi duoc so cho $name. Dung."
            exit 1
        fi
        note "da ghi so (khong chay): $name"
    done
    note "baseline xong: ${#pending[@]} file da ghi so."
    exit 0
fi

# --- Áp từng file -----------------------------------------------------------
note "se ap ${#pending[@]} file len $DB_NAME."
done_count=0
for name in "${pending[@]}"; do
    version="${name%.sql}"
    note "dang ap: $name"
    # Không --force: mysql dừng ở câu lỗi đầu tiên và thoát mã khác 0. Lỗi của
    # mysql (kèm số dòng trong file) ra thẳng stderr.
    if ! mysql_root "$DB_NAME" <"$migrations_dir/$name"; then
        note "LOI khi ap $name (xem loi cua mysql ngay tren)."
        if query "DELETE FROM schema_migrations WHERE version = '$version'"; then
            note "da xoa dong so cua $name: lan chay sau se ap lai file nay."
        else
            note "KHONG xoa duoc dong so cua $name: tu kiem bang schema_migrations."
        fi
        note "Lenh doi cau truc da chay truoc cho loi KHONG duoc hoan tac: chua tay roi chay lai."
        note "Dung. Da ap xong $done_count file truoc do; cac file sau $name chua ap."
        exit 1
    fi
    if ! record "$version"; then
        note "LOI: da ap $name nhung khong ghi duoc so. Tu ghi dong '$version' vao schema_migrations. Dung."
        exit 1
    fi
    done_count=$((done_count + 1))
done
note "xong: da ap $done_count file."
exit 0
