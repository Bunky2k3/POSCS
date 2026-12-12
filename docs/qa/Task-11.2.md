# QA Report - Task 11.2

**Kết luận:** APPROVED — Đạt yêu cầu Task 11.2 (0 lỗi 🔴, 0 lỗi 🟡, 0 lỗi 🟢).
**Kết quả `ant test`:** 2.450 pass / 0 fail / 0 error / 3 skipped (tổng 2.453 test trên 92 test suites; 3 integration test suites trong `test/poscs/integration/` mặc định bỏ qua theo `rules.md` §0; `BUILD SUCCESSFUL`).

**Phạm vi:** Task 11.2 — Script áp migration có ghi sổ cho production và quy ước đánh dấu file chỉ gieo dữ liệu mẫu (`deploy/db/migrate.sh`, 6 file migration `V9`, `V12`, `V15`, `V30`, `V33`, `V41`, `db/migrations/README.md`, `.github/workflows/tests.yml` job `docker`). Đã đối chiếu với `task_tracker_deploy.md`, `rules.md`, toàn bộ 46 file trong `db/migrations/` và định nghĩa `schema_migrations` trong `db/schema.sql`.

## Danh sách lỗi

Không có lỗi nào.

- Đã kiểm tra cú pháp `bash -n deploy/db/migrate.sh` (exit 0), bit thực thi trong git index (`100755`), định dạng UTF-8 không BOM / LF (`CR=0`), tính hợp lệ YAML của `.github/workflows/tests.yml`, và chạy 8 kịch bản giả lập `docker` trên `deploy/db/migrate.sh` (8/8 pass, bao gồm cả chạy `--status` / `--baseline` trên thư mục `db/migrations/` thật: 39 file chờ áp theo đúng thứ tự số, 7 file demo bị bỏ qua, 0 file còn lại sau `--baseline`).
- Đã kiểm tra toàn bộ 46 file trong `db/migrations/`: 6 file vừa gắn `-- poscs:demo-only` (`V9`, `V12`, `V15`, `V30`, `V33`, `V41`) chỉ thêm đúng 1 dòng comment đầu file, không thay đổi SQL; `V46` đã có sẵn dòng này; 5 file hỗn hợp cấu trúc + dữ liệu mẫu (`V28`, `V29`, `V31`, `V32`, `V34`) giữ nguyên không đánh dấu và đã liệt kê rõ trong `db/migrations/README.md`.

## Chi tiết kiểm tra

| Hạng mục | Kết quả |
|---|---|
| `deploy/db/migrate.sh` | Đạt. Gọi `mysql` bằng root trong container `mysql`, truyền `MYSQL_ROOT_PASSWORD` qua `--defaults-extra-file` (thoát `\` rồi `"`, không lộ trên dòng lệnh hay host), luôn đặt `--default-character-set=utf8mb4`. Chỉ nhận `^V([0-9]+)__[A-Za-z0-9_]+__[A-Za-z0-9_-]+\.sql$` (loại nguy cơ SQL injection cho `$version`), bỏ qua file mẫu `V{version}__{change_description}__{github_username}.sql`, chặn sớm nếu có file `.sql` sai quy ước tên. Sắp theo số (`sort -k1,1n -k2,2`), bỏ file đã có trong `schema_migrations`, bỏ file có dòng đầu `-- poscs:demo-only` (xử lý cả UTF-8 BOM, `\r`, khoảng trắng cuối) mà không ghi sổ kể cả ở `--baseline`. Áp xong mà file không tự ghi sổ thì tự bổ sung bằng `INSERT IGNORE`; lỗi giữa chừng thì xoá dòng sổ của file đó, dừng ngay và không áp file sau. Hỗ trợ đủ `--status`, `--baseline`, `--dir <thư mục>`, `-h`/`--help`; trả mã 2 khi sai tham số. Lưu LF, không BOM, mode git `100755`. |
| 6 file migration đánh dấu `-- poscs:demo-only` (`V9`, `V12`, `V15`, `V30`, `V33`, `V41`) | Đạt. `git diff main -- db/migrations/V*.sql` chỉ thêm đúng 1 dòng `-- poscs:demo-only` ở đầu mỗi file, không sửa SQL. Kiểm tra toàn bộ 46 file trong `db/migrations/`: `V9`, `V15`, `V30` chỉ có `ALTER TABLE ... AUTO_INCREMENT = 1` + dữ liệu mẫu; `V12`, `V33`, `V41`, `V46` chỉ có dữ liệu mẫu/test; các file danh mục (`V2`–`V8`, `V10`, `V22`, `V37`–`V40`, `V42`), backfill (`V18`, `V20`, `V21`, `V23`, `V24`, `V43`–`V45`) và hỗn hợp cũ (`V28`, `V29`, `V31`, `V32`, `V34`) đều giữ nguyên không đánh dấu. |
| `db/migrations/README.md` | Đạt. Giữ nguyên nội dung cũ, bổ sung mục `## Production` đủ 3 quy tắc khớp `task_tracker_deploy.md` và `deploy/db/migrate.sh`: đánh dấu `-- poscs:demo-only` (không trộn cấu trúc với dữ liệu mẫu, liệt kê rõ các file đã đánh dấu và 5 file hỗn hợp cũ), áp bằng `deploy/db/migrate.sh` (CSDL trước, code sau, `--status`, `--baseline`, lưu ý DDL auto-commit), và nguyên tắc migration trong một bản phát hành chỉ thêm cột/bảng. |
| `.github/workflows/tests.yml` (job `docker`) | Đạt. YAML hợp lệ; không đụng job `test` và `js`. Bước `Check deploy scripts are executable in git` đã kiểm thêm `deploy/db/migrate.sh` (`100755`). Hai bước mới phủ đủ yêu cầu: `--baseline` trên `schema.sql` xong `--status` rỗng và sổ khớp số file không demo (không có `V12`, `V46`); `--dir` thử `V9`/`V10` (thứ tự số, tiếng Việt UTF-8, tự ghi sổ khi file thiếu `INSERT`), `V11` (`-- poscs:demo-only`), chạy lần 2 không áp lại, `V12` lỗi cú pháp (thoát mã khác 0, xoá dòng sổ, dừng trước `V13`), file sai tên `v14__sai_ten__ci.sql` bị chặn, rồi dọn sạch dữ liệu thử để các bước sau chạy bình thường. |
| Phạm vi & Tiêu chí "Xong khi" (Checklist D, E, F) | Đạt trên máy dev. Đang ở đúng nhánh `chore/task-11.2-migrate-script`, `git log main..HEAD` rỗng (chưa có commit bước 1). Không đụng `db/schema.sql`, phần SQL các migration, `src/`, `web/`. `ant test` pass 100% (2.450/0/3). Máy dev chưa cài Docker nên job CI `docker` cần xác nhận xanh trên PR sau khi push. |

## Ghi chú ngoài phạm vi

- **File `task_tracker.md` đang có thay đổi sẵn trong working tree:** Đây là thay đổi kế hoạch Giai đoạn 14 có sẵn từ trước (không thuộc Task 11.2, giống lưu ý ở `docs/qa/Task-11.1.md`). Khi thực hiện `commit 11.2`, tuyệt đối **không** `git add task_tracker.md` (và nhớ đánh `[x]` trong `task_tracker_deploy.md`).
