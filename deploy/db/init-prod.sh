#!/usr/bin/env bash
# Khởi tạo CSDL poscs_db cho production (Task 11.3): đủ cấu trúc, chỉ có dữ
# liệu của các bảng danh mục, và MỘT tài khoản admin với mật khẩu tạm ngẫu
# nhiên (bị bắt đổi ở lần đăng nhập đầu). Không có tài khoản test, khách
# hàng, hợp đồng hay phiếu mẫu.
#
# Chạy MỘT LẦN trên máy chủ, trong thư mục repo, sau khi MySQL đã lên:
#
#   docker compose -f deploy/compose.yaml up -d mysql
#   deploy/db/init-prod.sh --admin-email <email cá nhân của admin>
#
# Email cá nhân là nơi nhận mã OTP khi admin dùng "Quên mật khẩu" (BR-03),
# nên phải là hộp thư thật mà admin đọc được.
#
# Các bước:
#   1. TỪ CHỐI CHẠY nếu poscs_db đã có bảng nào: script không bao giờ ghi đè
#      CSDL đang có dữ liệu.
#   2. Sinh mật khẩu tạm và băm bằng jBCrypt (deploy/db/HashPassword.java chạy
#      trong image tomcat, dùng đúng jbcrypt-0.4.jar nằm trong WAR). Lần đầu
#      lệnh này build image tomcat nếu chưa có, mất vài phút.
#   3. Nạp db/schema.sql vào CSDL tạm poscs_seed_tmp; dựng poscs_db từ cấu
#      trúc của CSDL tạm cộng dữ liệu của đúng các bảng trong
#      deploy/db/reference-tables.txt; xoá CSDL tạm. Dựng lại từ schema.sql mỗi
#      lần nên cấu trúc luôn khớp, chỉ phải giữ danh sách bảng.
#   4. deploy/db/migrate.sh --baseline (ghi sổ các file migration hiện có).
#   5. Tạo tài khoản admin (vai Admin, phòng Ban giám đốc, phải đổi mật khẩu).
#   6. In tóm tắt số dòng và mật khẩu tạm.
#
# Lỗi ở bước 3 trở đi thì script xoá các bảng nó vừa tạo trong poscs_db (lúc
# bắt đầu CSDL này chắc chắn không có bảng nào), để chạy lại được.
#
# MẬT KHẨU TẠM chỉ in ra màn hình MỘT LẦN ở cuối (stdout, dòng "Mat khau tam:"),
# không ghi file, không ghi log, không đi qua tham số dòng lệnh. Lỡ mất thì
# dùng "Quên mật khẩu" trên trang đăng nhập với email cá nhân ở trên.
# Mọi thông báo tiến độ ra stderr.
#
# Mật khẩu root của MySQL lấy từ biến MYSQL_ROOT_PASSWORD đã có sẵn trong
# container mysql (như deploy/db/migrate.sh), không đi qua máy chủ.
#
# KHÔNG chạy script này trên máy dev: poscs_db ở đó là CSDL có dữ liệu mẫu.
#
# Cần bash 4.4 trở lên và quyền chạy docker compose.
# Mã thoát: 0 xong, 1 có lỗi (kể cả poscs_db đã có bảng), 2 gọi sai cách.

set -uo pipefail

readonly DB_NAME="poscs_db"
readonly TMP_DB="poscs_seed_tmp"
readonly ADMIN_USERNAME="admin"
readonly ADMIN_ROLE="Admin"
readonly ADMIN_DEPARTMENT="Ban giám đốc"
# Họ tên giữ chỗ, ghép lại thành "Quản trị viên": admin tự sửa ở trang hồ sơ.
readonly ADMIN_LAST_NAME="Quản trị"
readonly ADMIN_FIRST_NAME="viên"
readonly PASSWORD_LENGTH=20
# Bỏ các ký tự dễ đọc nhầm khi chép tay: 0 O, 1 l I.
readonly PASSWORD_ALPHABET="ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789"
readonly EMAIL_PATTERN='^[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
readonly EMAIL_MAX_LENGTH=100
readonly TABLE_PATTERN='^[A-Za-z0-9_]+$'
readonly HASH_PATTERN='^\$2a\$[0-9]{2}\$[./A-Za-z0-9]{53}$'

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
compose_file="$script_dir/../compose.yaml"
schema_file="$script_dir/../../db/schema.sql"
tables_file="$script_dir/reference-tables.txt"
hash_source="$script_dir/HashPassword.java"
migrate_script="$script_dir/migrate.sh"

admin_email=""
tmp_created=0
target_touched=0
completed=0

usage() {
    echo "Cach dung: $0 --admin-email <email ca nhan cua admin>" >&2
}

note() {
    echo "init-prod.sh: $*" >&2
}

die() {
    note "LOI: $*"
    exit 1
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --admin-email)
            if [[ $# -lt 2 || -z "$2" ]]; then
                note "--admin-email thieu dia chi email."
                usage
                exit 2
            fi
            admin_email="$2"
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

if [[ -z "$admin_email" ]]; then
    note "thieu --admin-email."
    usage
    exit 2
fi
# Email đi thẳng vào câu SQL: chỉ nhận đúng dạng dưới đây (không có dấu nháy).
if [[ ! "$admin_email" =~ $EMAIL_PATTERN || ${#admin_email} -gt $EMAIL_MAX_LENGTH ]]; then
    note "email khong hop le (toi da $EMAIL_MAX_LENGTH ky tu): $admin_email"
    exit 2
fi

for required in "$compose_file" "$schema_file" "$tables_file" "$hash_source" "$migrate_script"; do
    [[ -f "$required" ]] || die "khong thay file $required"
done

# schema.sql được nạp vào CSDL TẠM. Nếu file tự chọn CSDL (USE) hay tạo, xoá
# CSDL thì nó có thể ghi vào chỗ khác: dừng ngay.
if grep -qiE '^[[:space:]]*(USE|CREATE[[:space:]]+DATABASE|DROP[[:space:]]+DATABASE)[[:space:]]' "$schema_file"; then
    die "db/schema.sql co lenh USE / CREATE DATABASE / DROP DATABASE: khong nap vao CSDL tam duoc."
fi

# --- Danh sách bảng danh mục -------------------------------------------------
reference_tables=()
declare -A is_reference=()
while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line//$'\r'/}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" ]] && continue
    if [[ ! "$line" =~ $TABLE_PATTERN ]]; then
        die "ten bang khong hop le trong reference-tables.txt: '$line'"
    fi
    if [[ -n "${is_reference[$line]:-}" ]]; then
        die "bang '$line' ghi hai lan trong reference-tables.txt"
    fi
    is_reference["$line"]=1
    reference_tables+=("$line")
done <"$tables_file"
if [[ ${#reference_tables[@]} -eq 0 ]]; then
    die "reference-tables.txt khong co bang nao."
fi

# --- Gọi mysql trong container ----------------------------------------------
# Mật khẩu root đưa qua file tuỳ chọn tạm trong bộ nhớ (process substitution),
# cùng cách với deploy/db/migrate.sh: thoát \ trước rồi ".
read -r -d '' mysql_in_container <<'EOS' || true
set -euo pipefail
password="${MYSQL_ROOT_PASSWORD:?Container mysql khong co bien MYSQL_ROOT_PASSWORD}"
password="${password//\\/\\\\}"
password="${password//\"/\\\"}"
exec mysql --defaults-extra-file=<(printf '[client]\npassword="%s"\n' "$password") \
    -uroot --default-character-set=utf8mb4 "$@"
EOS

# Chép từ CSDL $1 sang CSDL $2: toàn bộ cấu trúc, rồi dữ liệu của các bảng còn
# lại trong tham số. Dump chạy và được nạp ngay trong container, không ghi ra
# file và không đi qua máy chủ (tiếng Việt không bị đổi mã dọc đường).
#   - Bỏ AUTO_INCREMENT=<n> ở dòng cuối mỗi CREATE TABLE: bảng để trống phải
#     đếm lại từ 1, không nối tiếp dữ liệu mẫu của schema.sql.
#   - Không có DROP TABLE: CSDL đích đã được kiểm là không có bảng nào.
read -r -d '' copy_in_container <<'EOS' || true
set -euo pipefail
password="${MYSQL_ROOT_PASSWORD:?Container mysql khong co bien MYSQL_ROOT_PASSWORD}"
password="${password//\\/\\\\}"
password="${password//\"/\\\"}"
options() { printf '[client]\npassword="%s"\n' "$password"; }
src="$1"
dst="$2"
shift 2
mysqldump --defaults-extra-file=<(options) -uroot --default-character-set=utf8mb4 \
    --no-data --skip-add-drop-table --routines --set-gtid-purged=OFF "$src" \
    | sed -E '/^\) ENGINE=/ s/ AUTO_INCREMENT=[0-9]+//' \
    | mysql --defaults-extra-file=<(options) -uroot --default-character-set=utf8mb4 "$dst"
mysqldump --defaults-extra-file=<(options) -uroot --default-character-set=utf8mb4 \
    --no-create-info --skip-triggers --set-gtid-purged=OFF "$src" "$@" \
    | mysql --defaults-extra-file=<(options) -uroot --default-character-set=utf8mb4 "$dst"
EOS

# Băm mật khẩu đọc từ stdin, trong một container tạm của image tomcat (bản
# JDK). jbcrypt lấy từ chính WAR của image, nên đúng bản ứng dụng dùng.
read -r -d '' hash_in_container <<'EOS' || true
set -euo pipefail
work="$(mktemp -d)"
cd "$work"
jar xf "$CATALINA_HOME/webapps/POSCS.war" WEB-INF/lib/jbcrypt-0.4.jar
exec java -cp "$work/WEB-INF/lib/jbcrypt-0.4.jar" /opt/poscs-init/HashPassword.java
EOS

# mysql_root <tham số mysql...>: SQL đọc từ stdin của hàm.
mysql_root() {
    docker compose -f "$compose_file" exec -T mysql \
        bash -c "$mysql_in_container" mysql-root "$@"
}

# Chạy một câu SQL (không chọn CSDL), in kết quả dạng thô, không tiêu đề cột.
query() {
    mysql_root -N -B -e "$1" </dev/null
}

# Xoá mọi bảng của poscs_db. Chỉ gọi khi chính lượt chạy này đã tạo chúng.
wipe_target() {
    local tables table sql="SET FOREIGN_KEY_CHECKS = 0;"
    tables="$(query "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$DB_NAME'")" || return 1
    while IFS= read -r table; do
        table="${table%$'\r'}"
        [[ "$table" =~ $TABLE_PATTERN ]] || continue
        sql+=" DROP TABLE IF EXISTS \`$DB_NAME\`.\`$table\`;"
    done <<<"$tables"
    query "$sql"
}

on_exit() {
    local code=$?
    trap - EXIT
    if [[ $tmp_created -eq 1 ]]; then
        query "DROP DATABASE IF EXISTS \`$TMP_DB\`" \
            || note "KHONG xoa duoc CSDL tam $TMP_DB: tu xoa bang DROP DATABASE $TMP_DB."
    fi
    if [[ $target_touched -eq 1 && $completed -eq 0 ]]; then
        if wipe_target; then
            note "da xoa cac bang vua tao trong $DB_NAME: sua loi tren roi chay lai script."
        else
            note "KHONG don duoc $DB_NAME: xoa het bang trong do roi moi chay lai script."
        fi
    fi
    exit "$code"
}
trap on_exit EXIT
trap 'exit 1' INT TERM

# --- 1. poscs_db phải có sẵn và chưa có bảng nào -----------------------------
docker compose version >/dev/null 2>&1 || die "khong chay duoc 'docker compose'."

if ! db_exists="$(query "SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '$DB_NAME'")"; then
    note "khong ket noi duoc MySQL trong container."
    die "kiem: docker compose -f deploy/compose.yaml up -d mysql, cho container healthy roi chay lai."
fi
if [[ "$db_exists" != 1 ]]; then
    note "chua co CSDL $DB_NAME. MySQL tao no o lan khoi tao dau tien"
    die "(deploy/mysql/init/01-app-user.sh); kiem log: docker compose -f deploy/compose.yaml logs mysql."
fi
table_count="$(query "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$DB_NAME'")" \
    || die "khong dem duoc so bang cua $DB_NAME."
if [[ "$table_count" != 0 ]]; then
    note "$DB_NAME da co $table_count bang. Script nay chi khoi tao CSDL con trong,"
    die "khong bao gio ghi de CSDL dang co du lieu. Khong lam gi ca."
fi

# --- 2. Mật khẩu tạm và chuỗi băm --------------------------------------------
# Lấy byte ngẫu nhiên của hệ điều hành; bỏ các byte làm lệch phân bố (>= limit).
generate_password() {
    local out="" bytes byte size=${#PASSWORD_ALPHABET}
    local limit=$((256 - 256 % size))
    while ((${#out} < PASSWORD_LENGTH)); do
        # od lỗi hoặc không ra byte nào (thiếu od, không đọc được /dev/urandom)
        # thì thoát, không lặp mãi: chỗ gọi báo lỗi vì mật khẩu thiếu độ dài.
        bytes="$(od -An -N64 -tu1 /dev/urandom)" || return 1
        [[ -n "${bytes//[[:space:]]/}" ]] || return 1
        for byte in $bytes; do
            ((byte < limit)) || continue
            out+="${PASSWORD_ALPHABET:byte % size:1}"
            ((${#out} == PASSWORD_LENGTH)) && break
        done
    done
    printf '%s' "$out"
}

temp_password="$(generate_password)"
if [[ ${#temp_password} -ne $PASSWORD_LENGTH ]]; then
    die "khong sinh duoc mat khau tam (khong doc duoc /dev/urandom?)."
fi

note "dang bam mat khau tam trong image tomcat (lan dau phai build image, mat vai phut)..."
# printf là lệnh có sẵn của bash: mật khẩu đi qua stdin, không hiện trong ps.
hash_output="$(printf '%s' "$temp_password" | docker compose -f "$compose_file" run --rm --no-deps -T \
    -v "$hash_source:/opt/poscs-init/HashPassword.java:ro" \
    tomcat bash -c "$hash_in_container")" \
    || die "khong bam duoc mat khau (xem loi ngay tren). Chua dung gi toi $DB_NAME."
password_hash="$(printf '%s\n' "$hash_output" | tr -d '\r' | grep -v '^[[:space:]]*$' | tail -n 1)"
if [[ ! "$password_hash" =~ $HASH_PATTERN ]]; then
    die "ket qua bam khong phai chuoi jBCrypt \$2a\$. Chua dung gi toi $DB_NAME."
fi

# --- 3. CSDL tạm từ schema.sql, rồi dựng poscs_db ----------------------------
note "nap db/schema.sql vao CSDL tam $TMP_DB..."
tmp_created=1
query "DROP DATABASE IF EXISTS \`$TMP_DB\`;
       CREATE DATABASE \`$TMP_DB\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci" \
    || die "khong tao duoc CSDL tam $TMP_DB."
mysql_root "$TMP_DB" <"$schema_file" || die "nap db/schema.sql vao $TMP_DB bi loi (xem loi cua mysql ngay tren)."

# Mọi bảng trong danh sách phải có trong schema.sql.
tmp_tables="$(query "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$TMP_DB'")" \
    || die "khong doc duoc danh sach bang cua $TMP_DB."
declare -A in_schema=()
while IFS= read -r table; do
    table="${table%$'\r'}"
    [[ -n "$table" ]] && in_schema["$table"]=1
done <<<"$tmp_tables"
for table in "${reference_tables[@]}"; do
    [[ -n "${in_schema[$table]:-}" ]] \
        || die "bang '$table' trong reference-tables.txt khong co trong db/schema.sql."
done
for table in users schema_migrations; do
    [[ -n "${in_schema[$table]:-}" ]] || die "db/schema.sql khong tao bang '$table'."
    [[ -z "${is_reference[$table]:-}" ]] || die "bang '$table' khong duoc nam trong reference-tables.txt."
done

# Bảng danh mục không được trỏ (có giá trị) sang bảng sẽ để trống: dữ liệu chép
# sang sẽ mồ côi. Ví dụ branch_info.updated_by trỏ users, phải đang NULL.
foreign_keys="$(query "SELECT TABLE_NAME, COLUMN_NAME, REFERENCED_TABLE_NAME
                         FROM information_schema.KEY_COLUMN_USAGE
                        WHERE TABLE_SCHEMA = '$TMP_DB' AND REFERENCED_TABLE_NAME IS NOT NULL")" \
    || die "khong doc duoc khoa ngoai cua $TMP_DB."
while IFS=$'\t' read -r table column referenced; do
    referenced="${referenced%$'\r'}"
    [[ -n "$table" && -n "${is_reference[$table]:-}" && -z "${is_reference[$referenced]:-}" ]] || continue
    [[ "$column" =~ $TABLE_PATTERN ]] || die "ten cot la: $table.$column"
    dangling="$(query "SELECT COUNT(*) FROM \`$TMP_DB\`.\`$table\` WHERE \`$column\` IS NOT NULL")" \
        || die "khong kiem duoc $table.$column."
    if [[ "$dangling" != 0 ]]; then
        die "bang danh muc $table co $dangling dong tro sang bang '$referenced' (cot $column), ma '$referenced' de trong tren production."
    fi
done <<<"$foreign_keys"

# Vai và phòng của admin tra theo tên trong dữ liệu gieo sẵn: không thấy thì dừng.
admin_lookup="$(query "SELECT
    (SELECT COUNT(*) FROM \`$TMP_DB\`.roles WHERE role_name = '$ADMIN_ROLE'),
    (SELECT COUNT(*) FROM \`$TMP_DB\`.departments WHERE department_name = '$ADMIN_DEPARTMENT')")" \
    || die "khong tra duoc vai tro va phong ban trong $TMP_DB."
if [[ "${admin_lookup%$'\r'}" != $'1\t1' ]]; then
    die "khong thay dung mot vai '$ADMIN_ROLE' va mot phong '$ADMIN_DEPARTMENT' trong du lieu gieo san cua db/schema.sql."
fi

note "dung $DB_NAME: cau truc day du, du lieu cua ${#reference_tables[@]} bang danh muc..."
target_touched=1
docker compose -f "$compose_file" exec -T mysql \
    bash -c "$copy_in_container" copy-db "$TMP_DB" "$DB_NAME" "${reference_tables[@]}" </dev/null \
    || die "chep tu $TMP_DB sang $DB_NAME bi loi (xem loi ngay tren)."

# --- 4. Ghi sổ migration -----------------------------------------------------
note "ghi so cac file migration hien co (migrate.sh --baseline)..."
bash "$migrate_script" --baseline || die "migrate.sh --baseline bi loi."
pending="$(bash "$migrate_script" --status 2>/dev/null)" || die "migrate.sh --status bi loi."
if [[ -n "$pending" ]]; then
    die "sau --baseline van con file migration cho ap: $(printf '%s' "$pending" | tr '\n' ' ')"
fi

# --- 5. Tài khoản admin ------------------------------------------------------
# Câu SQL đi qua stdin. Chuỗi băm chỉ gồm chữ, số, $ . / và email đã qua
# EMAIL_PATTERN, nên không ký tự nào thoát được khỏi dấu nháy.
note "tao tai khoan $ADMIN_USERNAME..."
mysql_root "$DB_NAME" <<SQL || die "khong tao duoc tai khoan $ADMIN_USERNAME."
INSERT INTO users
  (username, password_hash, must_change_password, role_id, last_name, first_name,
   personal_email, department_id, hire_date)
SELECT '$ADMIN_USERNAME', '$password_hash', 1, r.role_id, '$ADMIN_LAST_NAME', '$ADMIN_FIRST_NAME',
       '$admin_email', d.department_id, CURDATE()
  FROM roles r
  JOIN departments d ON d.department_name = '$ADMIN_DEPARTMENT'
 WHERE r.role_name = '$ADMIN_ROLE';
SQL

# --- 6. Kiểm lại và tóm tắt --------------------------------------------------
admin_check="$(query "SELECT COUNT(*), COALESCE(SUM(username = '$ADMIN_USERNAME' AND must_change_password = 1
                                                   AND is_deleted = 0 AND password_hash LIKE '\$2a\$%'), 0)
                        FROM \`$DB_NAME\`.users")" || die "khong doc duoc bang users."
if [[ "${admin_check%$'\r'}" != $'1\t1' ]]; then
    die "bang users khong co dung mot tai khoan $ADMIN_USERNAME phai doi mat khau (ket qua: $admin_check)."
fi

final_tables="$(query "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA = '$DB_NAME' ORDER BY TABLE_NAME")" \
    || die "khong doc duoc danh sach bang cua $DB_NAME."
count_sql=""
while IFS= read -r table; do
    table="${table%$'\r'}"
    [[ "$table" =~ $TABLE_PATTERN ]] || continue
    count_sql+="${count_sql:+ UNION ALL }SELECT '$table', COUNT(*) FROM \`$DB_NAME\`.\`$table\`"
done <<<"$final_tables"
counts="$(query "$count_sql")" || die "khong dem duoc so dong cac bang cua $DB_NAME."

summary=()
table_total=0
while IFS=$'\t' read -r table rows; do
    rows="${rows%$'\r'}"
    [[ -n "$table" ]] || continue
    table_total=$((table_total + 1))
    if [[ -n "${is_reference[$table]:-}" ]]; then
        [[ "$rows" != 0 ]] || die "bang danh muc $table khong co dong nao sau khi chep."
        summary+=("$(printf '  %-28s %s' "$table" "$rows")")
    elif [[ "$table" != users && "$table" != schema_migrations && "$rows" != 0 ]]; then
        die "bang $table co $rows dong, dang le phai trong."
    fi
done <<<"$counts"

completed=1

echo "Da khoi tao $DB_NAME: $table_total bang."
echo "So dong cac bang danh muc:"
printf '%s\n' "${summary[@]}"
echo "  users                        1"
echo "Moi bang khac de trong."
echo
echo "Tai khoan: $ADMIN_USERNAME"
echo "Mat khau tam: $temp_password"
note "GHI LAI MAT KHAU TAM NGAY: no chi hien mot lan nay, khong luu o dau ca."
note "Lan dang nhap dau he thong bat doi mat khau, roi bo sung ho so ca nhan."
note "Lo mat thi dung 'Quen mat khau' voi email $admin_email."
exit 0
