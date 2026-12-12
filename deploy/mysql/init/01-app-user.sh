#!/bin/bash
# Chạy MỘT LẦN, lúc MySQL khởi tạo thư mục dữ liệu còn trống (image mysql chạy
# mọi file trong /docker-entrypoint-initdb.d). Thư mục dữ liệu đã có thì MySQL
# bỏ qua file này: đổi DB_USER / DB_PASSWORD về sau phải sửa tay trong MySQL.
#
# Tạo CSDL poscs_db (utf8mb4) và tài khoản app ${DB_USER} chỉ có quyền đọc ghi
# dữ liệu, không đổi được cấu trúc (Task 11.1). Đổi cấu trúc là việc của root
# qua script migration.
#
# Quyền SELECT, INSERT, UPDATE, DELETE là đủ cho code hiện tại: đã soát
# src/java, không có LOCK TABLES, CREATE TEMPORARY TABLE, TRUNCATE, thủ tục
# hay trigger. Câu SELECT ... FOR UPDATE (nhiều DAO dùng) cần SELECT cộng
# UPDATE hoặc DELETE, đã có.
#
# Image mysql "source" file .sh không có quyền chạy, hoặc chạy riêng file có
# quyền chạy. Toàn bộ thân nằm trong ( ... ) để set -euo pipefail không lọt ra
# script khởi tạo của image khi bị source.
(
    set -euo pipefail

    root_password="${MYSQL_ROOT_PASSWORD:?Thieu bien MYSQL_ROOT_PASSWORD trong deploy/.env}"
    db_user="${DB_USER:?Thieu bien DB_USER trong deploy/.env}"
    db_password="${DB_PASSWORD:?Thieu bien DB_PASSWORD trong deploy/.env}"

    # Tên tài khoản đi thẳng vào câu SQL: chỉ nhận chữ, số, gạch dưới.
    if [[ ! "$db_user" =~ ^[A-Za-z0-9_]{1,32}$ ]]; then
        echo "01-app-user.sh: DB_USER chi duoc gom chu, so, gach duoi (toi da 32 ky tu)." >&2
        exit 1
    fi
    if [[ "$db_user" == "root" ]]; then
        echo "01-app-user.sh: DB_USER khong duoc la root." >&2
        exit 1
    fi

    # Mật khẩu nằm trong chuỗi SQL '...': nhân đôi dấu \ và thoát dấu '.
    password_sql="${db_password//\\/\\\\}"
    password_sql="${password_sql//\'/\\\'}"

    # Mật khẩu root nằm trong password="..." của file tuỳ chọn MySQL: trình
    # đọc file đó hiểu \\ là \ và \" là ", còn dấu " lẻ làm nó tưởng chuỗi đã
    # đóng và cắt mất phần sau dấu # (coi là chú thích). Thoát \ trước rồi ".
    root_password_ini="${root_password//\\/\\\\}"
    root_password_ini="${root_password_ini//\"/\\\"}"

    # Mật khẩu root đưa qua file tạm trong bộ nhớ (process substitution),
    # không qua tham số dòng lệnh, đúng cách script khởi tạo của image mysql
    # làm. --defaults-extra-file phải là tham số đầu tiên.
    mysql --defaults-extra-file=<(printf '[client]\npassword="%s"\n' "$root_password_ini") \
        --protocol=socket --socket="${SOCKET:-/var/run/mysqld/mysqld.sock}" -uroot <<SQL
CREATE DATABASE IF NOT EXISTS \`poscs_db\`
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${db_user}'@'%' IDENTIFIED BY '${password_sql}';
GRANT SELECT, INSERT, UPDATE, DELETE ON \`poscs_db\`.* TO '${db_user}'@'%';
SQL

    echo "01-app-user.sh: da tao CSDL poscs_db va tai khoan ${db_user} (SELECT, INSERT, UPDATE, DELETE)."
)
