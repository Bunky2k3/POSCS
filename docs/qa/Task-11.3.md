# QA Report - Task 11.3

**Kết luận:** APPROVED (0 lỗi 🔴, 0 lỗi 🟡, 1 lỗi 🟢).
**Kết quả `ant test`:** 2.450 pass / 0 fail / 0 error / 3 skipped (tổng 2.453 test trên 92 test suites; 3 integration test suites trong `test/poscs/integration/` mặc định bỏ qua theo `rules.md` §0; `BUILD SUCCESSFUL`).

**Phạm vi:** Task 11.3 — Khởi tạo CSDL production trống + danh mục, một tài khoản `admin` mật khẩu tạm (`deploy/db/reference-tables.txt`, `deploy/db/init-prod.sh`, `deploy/db/HashPassword.java`, `deploy/smoke.sh`, `db/migrations/README.md`, `.github/workflows/tests.yml` job `docker`). Đã đối chiếu với `task_tracker_deploy.md`, `rules.md`, `docs/SPEC.md` (`BR-03`, `NFR-09`, `NFR-11`), `db/schema.sql`, `Dockerfile`, `deploy/compose.yaml`, `AuthenticationFilter.java`, `AuthService.java`, và `EmployeeService.java`.

## Danh sách lỗi

- [x] 🟢 `deploy/db/init-prod.sh` › `generate_password()` (dòng ~263–274)
  - *Đã sửa (fix 11.3):* theo gợi ý, `od` lỗi hoặc không ra byte nào thì hàm `return 1`, chỗ gọi báo "khong sinh duoc mat khau tam" và thoát mã 1 trước khi gọi Docker hay đụng `poscs_db`. Thử bằng `od` giả (thoát mã 1; thoát 0 nhưng không in gì): script thoát mã 1 ngay, không treo; chạy bình thường vẫn ra mật khẩu 20 ký tự. Không có test Java (script bash ngoài `src/`).
  - Vi phạm: Phòng thủ lỗi tài nguyên (Checklist B / `rules.md` §4).
  - Mô tả: Script dùng `set -uo pipefail` (không bật `-e`). Nếu `od -An -N64 -tu1 /dev/urandom` lỗi (ví dụ thiếu `od` hoặc không đọc được `/dev/urandom`), vòng `for` chạy 0 lượt và vòng `while ((${#out} < PASSWORD_LENGTH))` sẽ lặp vô hạn thay vì thoát để đi vào nhánh báo lỗi `if [[ ${#temp_password} -ne $PASSWORD_LENGTH ]]` ở dòng 277.
  - Gợi ý sửa:
    ```bash
    generate_password() {
        local out="" bytes byte size=${#PASSWORD_ALPHABET}
        local limit=$((256 - 256 % size))
        while ((${#out} < PASSWORD_LENGTH)); do
            bytes="$(od -An -N64 -tu1 /dev/urandom)" || return 1
            [[ -n "$bytes" ]] || return 1
            for byte in $bytes; do
                ((byte < limit)) || continue
                out+="${PASSWORD_ALPHABET:byte % size:1}"
                ((${#out} == PASSWORD_LENGTH)) && break
            done
        done
        printf '%s' "$out"
    }
    ```

## Chi tiết kiểm tra

| Hạng mục | Kết quả |
|---|---|
| `deploy/db/reference-tables.txt` | Đạt. Liệt kê đúng 10 bảng danh mục (`roles`, `departments`, `provinces`, `districts`, `productcategories`, `products`, `productimages`, `productcatalogues`, `customer_evaluation_rules`, `branch_info`) kèm lý do tiếng Việt. Đã đối chiếu toàn bộ các câu `INSERT` trong `db/schema.sql`: không bỏ sót bảng danh mục nào và không lẫn bảng dữ liệu mẫu (`users`, `addresses`, `enterprises`, `enterprise_roles`, `enterprisecontacts`, `user_provinces`, `contracts` và các bảng con, `technicalrequests`, `technicalrequesthistory`). Lưu UTF-8, LF (`CR=0`). |
| `deploy/db/init-prod.sh` | Đạt (kèm 1 lưu ý 🟢 ở trên). Cú pháp `bash -n` hợp lệ (exit 0), lưu LF (`CR=0`), mode trong git index `100755`. Chặn chạy nếu `poscs_db` đã có bảng nào (trước khi sinh/in mật khẩu hay chạm dữ liệu); kiểm tra `db/schema.sql` không chứa `USE`/`CREATE DATABASE`/`DROP DATABASE`; nạp vào `poscs_seed_tmp`, chép `--no-data` (xoá `AUTO_INCREMENT=<n>`) + `--no-create-info` đúng các bảng danh mục với `--default-character-set=utf8mb4` ngay trong container `mysql` (đáp ứng `NFR-09`); kiểm tra khoá ngoại không trỏ mồ côi sang bảng trống; tự dọn `poscs_seed_tmp` và các bảng vừa tạo nếu lỗi giữa chừng (`on_exit` trap); chạy `migrate.sh --baseline` và kiểm `--status` rỗng; tạo tài khoản `admin` (`Admin`, `Ban giám đốc`, `must_change_password = 1`, `hire_date = CURDATE()`, `personal_email` bắt buộc đáp ứng `BR-03` và kiểm định dạng + giới hạn 100 ký tự khớp `users.personal_email`); mật khẩu tạm 20 ký tự ngẫu nhiên không lệch phân bố, truyền qua stdin không qua CLI arg, băm bằng jBCrypt `$2a$` đáp ứng `NFR-11`, in một lần kèm tóm tắt số dòng. |
| `deploy/db/HashPassword.java` | Đạt. Nằm ngoài `src/` nên không vào WAR; đọc mật khẩu từ stdin (từ chối mọi tham số dòng lệnh với exit 2), bỏ `\r`/`\n` cuối, từ chối stdin rỗng (exit 1), băm bằng `BCrypt.hashpw(password, BCrypt.gensalt())` khớp `AuthService` và `EmployeeService` và tự kiểm lại `BCrypt.checkpw`. Đã chạy thử trực tiếp bằng `java -cp lib/jbcrypt-0.4.jar deploy/db/HashPassword.java` (ra chuỗi `$2a$10$...`, exit 0; truyền arg trả exit 2; stdin rỗng trả exit 1). |
| `deploy/smoke.sh` | Đạt. Cú pháp `bash -n` hợp lệ (exit 0), mode `100755`. Hỗ trợ `SMOKE_EXPECT_PASSWORD_CHANGE=1` kiểm đúng chuyển hướng `/POSCS/dashboard` → `302` tới `$base/POSCS/changePassword.jsp?onboarding=1` (khớp `AuthenticationFilter.java:228-229`) và trang đổi mật khẩu trả `200`; giữ nguyên tương thích khi không đặt biến và báo lỗi rõ nếu tài khoản còn mật khẩu tạm. |
| `db/migrations/README.md` | Đạt. Bổ sung mục 4 trong `## Production` đúng yêu cầu Task 11.3: bảng mới mặc định để trống trên production; bảng danh mục mới cần gieo trong migration thường (không đánh dấu demo-only), cập nhật `schema.sql`, và thêm vào `deploy/db/reference-tables.txt` (không có khoá ngoại trỏ sang bảng ngoài danh sách). |
| `.github/workflows/tests.yml` (job `docker`) | Đạt. YAML hợp lệ; không đụng job `test` và `js`. Đã kiểm thêm bit thực thi `100755` cho `deploy/db/init-prod.sh`. Thay bước nạp `schema.sql` bằng `init-prod.sh`, che `temp_pw` bằng `::add-mask::` và lọc dòng `Mat khau tam:` khỏi log; kiểm đủ `users` = 1 dòng (`admin`, `must_change_password = 1`, `Admin`, `Ban giám đốc`, `$2a$`, `personal_email`, `hire_date = CURDATE()`), các bảng nghiệp vụ trống, 10 bảng danh mục có dữ liệu + đúng UTF-8 tiếng Việt, `branch_info.updated_by IS NULL`, `poscs_seed_tmp` đã xoá, `migrate.sh --status` rỗng và sổ khớp số file không demo; kiểm chạy lần hai thoát mã khác 0, không in mật khẩu và không đổi CSDL; cập nhật bước `Smoke test` dùng `ADMIN_TEMP_PASSWORD` với `SMOKE_EXPECT_PASSWORD_CHANGE: '1'`. |
| Phạm vi & Tiêu chí "Xong khi" (Checklist D, E, F) | Đạt trên máy dev. Đang ở đúng nhánh `chore/task-11.3-init-prod-db`, `git log main..HEAD` rỗng (chưa có commit bước 1). Không đụng `db/schema.sql`, `src/`, `web/`. `ant test` pass 100% (2.450/0/3). Máy dev chưa cài Docker nên job CI `docker` cần xác nhận xanh trên PR sau khi push. |

## Ghi chú ngoài phạm vi

- **File `task_tracker.md` đang có thay đổi sẵn trong working tree:** Đây là thay đổi kế hoạch Giai đoạn 14 có sẵn từ trước (không thuộc Task 11.3, tương tự `docs/qa/Task-11.1.md` và `docs/qa/Task-11.2.md`). Khi thực hiện `commit 11.3`, tuyệt đối **không** `git add task_tracker.md` (và nhớ đánh `[x]` trong `task_tracker_deploy.md`).
- **Kiểm tra cố định 10 bảng trong `.github/workflows/tests.yml` (dòng 322):** Dòng `[ "$(printf '%s\n' "$tables" | wc -l)" = 10 ]` hợp lý cho Task 11.3, nhưng khi sau này có task thêm bảng danh mục mới vào `deploy/db/reference-tables.txt` theo quy tắc 4 trong `db/migrations/README.md`, cần nhớ cập nhật con số này trong workflow.
