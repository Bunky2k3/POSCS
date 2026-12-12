#!/usr/bin/env bash
# Kiểm nhanh POSCS sau mỗi lần dựng hoặc cập nhật (Task 11.1, dùng lại trên VPS
# ở Task 11.7). Chạy trên máy chủ, trong thư mục repo:
#
#   deploy/smoke.sh https://<tên miền>
#
# Các mục kiểm:
#   1. /POSCS/login.jsp trả 200 (chờ tối đa SMOKE_WAIT giây, mặc định 180, cho
#      Tomcat triển khai xong WAR).
#   2. "/" chuyển hướng sang /POSCS/.
#   3. Cookie phiên có Secure và HttpOnly (NFR-20).
#   4. Giờ trong container tomcat là +07.
#   5. Chỉ khi có cả hai biến môi trường SMOKE_USER và SMOKE_PASSWORD: đăng
#      nhập bằng csrfToken lấy từ trang login, rồi mở dashboard. Mật khẩu chỉ
#      đọc từ biến môi trường, không nhận qua tham số dòng lệnh (lộ trong ps và
#      lịch sử lệnh). Ví dụ:
#        read -rsp 'Mat khau: ' SMOKE_PASSWORD; echo; export SMOKE_PASSWORD
#        SMOKE_USER=admin deploy/smoke.sh https://<tên miền>
#      Tài khoản còn mật khẩu tạm (admin vừa tạo bằng deploy/db/init-prod.sh,
#      Task 11.3) không vào được dashboard mà bị chuyển sang trang đổi mật
#      khẩu. Muốn kiểm đúng điều đó thì đặt thêm SMOKE_EXPECT_PASSWORD_CHANGE=1:
#      khi ấy vào được dashboard mới là hỏng.
#
# Với https://localhost hoặc https://127.0.0.1, chứng chỉ do Caddy tự ký nên bỏ
# qua kiểm chứng chỉ (curl -k); với tên miền thật, chứng chỉ phải hợp lệ.
# Cần bash, curl, và quyền chạy docker compose (mục 4).
# Mã thoát: 0 qua hết, 1 có mục hỏng, 2 gọi sai cách.

set -uo pipefail

if [[ $# -ne 1 ]]; then
    echo "Cach dung: $0 https://<ten mien>" >&2
    exit 2
fi
base="${1%/}"
if [[ "$base" != https://* ]]; then
    echo "URL phai bat dau bang https:// (vi du https://poscs.example.com)" >&2
    exit 2
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
compose_file="$script_dir/compose.yaml"

curl_opts=(--silent --show-error --max-time 20)
host="${base#https://}"
host="${host%%/*}"
host="${host%:*}"
case "$host" in
    localhost | 127.0.0.1) curl_opts+=(--insecure) ;;
esac

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
ok() { echo "OK   $*"; }
fail() {
    echo "LOI  $*"
    failures=$((failures + 1))
}

# In "<mã HTTP> <đích chuyển hướng>" của một request; lỗi kết nối thì "000 ".
status_and_target() {
    curl "${curl_opts[@]}" -o /dev/null -w '%{http_code} %{redirect_url}' "$@" || true
}

login_url="$base/POSCS/login.jsp"

# ----- 1. Trang đăng nhập -----
wait_secs="${SMOKE_WAIT:-180}"
deadline=$((SECONDS + wait_secs))
while :; do
    read -r code _ <<<"$(status_and_target "$login_url" 2>/dev/null)"
    [[ "$code" == 200 ]] && break
    ((SECONDS >= deadline)) && break
    sleep 3
done
if [[ "$code" == 200 ]]; then
    ok "Trang dang nhap tra 200 ($login_url)"
else
    fail "Trang dang nhap tra ${code:-000} sau ${wait_secs} giay ($login_url)"
fi

# ----- 2. "/" chuyển sang /POSCS/ -----
read -r code target <<<"$(status_and_target "$base/")"
if [[ "$code" =~ ^30[1278]$ && "$target" == "$base/POSCS/" ]]; then
    ok "/ chuyen huong $code sang $target"
else
    fail "/ tra $code, chuyen huong toi '${target}' (can chuyen sang $base/POSCS/)"
fi

# ----- 3. Cookie phiên có Secure và HttpOnly -----
headers="$work/login.headers"
curl "${curl_opts[@]}" -o /dev/null -D "$headers" "$login_url" || true
cookie_line="$(grep -i '^set-cookie:[[:space:]]*JSESSIONID=' "$headers" 2>/dev/null | head -n 1 | tr -d '\r')"
if [[ -z "$cookie_line" ]]; then
    fail "Trang dang nhap khong tra cookie phien JSESSIONID"
else
    # Không in giá trị phiên, chỉ in các thuộc tính sau dấu ; đầu tiên.
    attributes="${cookie_line#*;}"
    lower="${cookie_line,,}"
    re_secure=';[[:space:]]*secure[[:space:]]*(;|$)'
    re_httponly=';[[:space:]]*httponly[[:space:]]*(;|$)'
    missing=()
    [[ "$lower" =~ $re_secure ]] || missing+=(Secure)
    [[ "$lower" =~ $re_httponly ]] || missing+=(HttpOnly)
    if ((${#missing[@]} == 0)); then
        ok "Cookie phien co Secure va HttpOnly (JSESSIONID=...;${attributes})"
    else
        fail "Cookie phien thieu ${missing[*]} (JSESSIONID=...;${attributes})"
    fi
fi

# ----- 4. Giờ trong container tomcat -----
# stderr tách riêng: compose có thể in cảnh báo, không được lẫn vào kết quả date.
offset="$(docker compose -f "$compose_file" exec -T tomcat date +%z 2>"$work/docker.err")"
rc=$?
offset="${offset//$'\r'/}"
if [[ $rc -eq 0 && "$offset" == "+0700" ]]; then
    ok "Gio trong container tomcat la +07 ($offset)"
else
    fail "Gio trong container tomcat: '${offset}' (can +0700). $(tr '\n' ' ' <"$work/docker.err")"
fi

# ----- 5. Đăng nhập (chỉ khi có SMOKE_USER, SMOKE_PASSWORD) -----
if [[ -z "${SMOKE_USER:-}" && -z "${SMOKE_PASSWORD:-}" ]]; then
    echo "BO   Dang nhap: khong co SMOKE_USER, SMOKE_PASSWORD nen bo qua"
elif [[ -z "${SMOKE_USER:-}" || -z "${SMOKE_PASSWORD:-}" ]]; then
    fail "Dang nhap: can dat ca SMOKE_USER va SMOKE_PASSWORD"
else
    jar="$work/cookies.txt"
    page="$work/login.html"
    curl "${curl_opts[@]}" -c "$jar" -b "$jar" -o "$page" "$login_url" || true
    token="$(sed -n 's/.*name="csrfToken"[[:space:]]*value="\([^"]*\)".*/\1/p' "$page" 2>/dev/null | head -n 1)"
    if [[ -z "$token" ]]; then
        fail "Dang nhap: khong tim thay csrfToken tren trang dang nhap"
    else
        # Mật khẩu đi qua stdin (printf là lệnh có sẵn của bash, không tạo tiến
        # trình mới), nên không hiện trong danh sách tiến trình.
        read -r code target <<<"$(printf '%s' "$SMOKE_PASSWORD" | status_and_target \
            -c "$jar" -b "$jar" \
            --data-urlencode "csrfToken=$token" \
            --data-urlencode "username=$SMOKE_USER" \
            --data-urlencode "password@-" \
            "$base/POSCS/login")"
        # Đăng nhập đúng hay sai đều trả 302, chỉ khác đích chuyển hướng.
        if [[ "$code" == 302 && "$target" == "$base/POSCS/dashboard" ]]; then
            read -r dcode dtarget <<<"$(status_and_target -c "$jar" -b "$jar" "$base/POSCS/dashboard")"
            # Đích AuthenticationFilter ép tới khi tài khoản còn mật khẩu tạm.
            change_url="$base/POSCS/changePassword.jsp?onboarding=1"
            if [[ "${SMOKE_EXPECT_PASSWORD_CHANGE:-}" == 1 ]]; then
                if [[ "$dcode" == 302 && "$dtarget" == "$change_url" ]]; then
                    read -r pcode ptarget <<<"$(status_and_target -c "$jar" -b "$jar" "$change_url")"
                    if [[ "$pcode" == 200 ]]; then
                        ok "Dang nhap $SMOKE_USER (mat khau tam): dashboard chuyen sang $dtarget, trang doi mat khau tra 200"
                    else
                        fail "Dang nhap $SMOKE_USER (mat khau tam): trang doi mat khau tra $pcode chuyen sang '${ptarget}'"
                    fi
                else
                    fail "Dang nhap $SMOKE_USER: can bi chuyen sang trang doi mat khau, nhung dashboard tra $dcode chuyen sang '${dtarget}'"
                fi
            elif [[ "$dcode" == 200 ]]; then
                ok "Dang nhap $SMOKE_USER: $code chuyen sang $target, dashboard tra 200"
            elif [[ "$dcode" == 302 && "$dtarget" == "$change_url" ]]; then
                fail "Dang nhap $SMOKE_USER: tai khoan con mat khau tam, bi chuyen sang trang doi mat khau (doi mat khau truoc, hoac dat SMOKE_EXPECT_PASSWORD_CHANGE=1)"
            else
                fail "Dang nhap $SMOKE_USER: $code chuyen sang $target, nhung dashboard tra $dcode chuyen sang '${dtarget}'"
            fi
        else
            fail "Dang nhap $SMOKE_USER khong thanh cong: $code chuyen sang '${target}'"
        fi
    fi
fi

if ((failures == 0)); then
    echo "Smoke test: qua het."
    exit 0
fi
echo "Smoke test: $failures muc hong."
exit 1
