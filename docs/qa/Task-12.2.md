# QA Report - Task 12.2

**Kết luận:** CẦN SỬA
**Kết quả `ant test`:** 2.439 pass / 0 fail / 0 error / 3 skipped (92 test suites: 89 unit test suites pass 100%, tăng +2 test ở `CustomerDetailControllerTest` từ 5 lên 7; 3 integration test suites trong `test/poscs/integration/` mặc định bỏ qua theo `rules.md` §0; `BUILD SUCCESSFUL`). Ngoài ra đã chạy `node --test 'test/js/**/*.test.js'` → **37 pass / 0 fail** (tăng +6 test từ `test/js/sdt-nhan-vien.test.js`).
**Kiểm tra JSP:** `ant compile-jsps` trả `BUILD SUCCESSFUL` (nhưng trên máy này `compile.jsps=false` bỏ qua bước dịch); đã biên dịch kiểm chứng trực tiếp bằng `org.apache.jasper.JspC -compile` của Tomcat 11.0 cho toàn bộ 8 file JSP sửa (`jsp/sale/listcontract.jsp`, `jsp/technical/viewdetailProduct.jsp`, `jsp/sale/viewcustomerdetail.jsp`, `jsp/admin/addEmployee.jsp`, `jsp/admin/updateEmployee.jsp`, `jsp/admin/branchInfo.jsp`, `jsp/customersupport/listTicket.jsp`, `jsp/guide/customer.jsp`) → `Generation completed with [0] errors` (exit code 0).

**Phạm vi:** Task 12.2 — Lỗi hiển thị ở danh sách hợp đồng (`.delivery-tag`), chi tiết sản phẩm (`.status-pill` và ô Mô tả), hồ sơ khách hàng (link mã phiếu và ẩn tab Phiếu hỗ trợ kỹ thuật đối với vai Tổng hợp), kiểm tra SĐT phía trình duyệt ở form thêm/sửa nhân viên, nút Hướng dẫn ở trang Thông tin chi nhánh, thống nhất nhãn nút hộp thoại xoá ở danh sách phiếu, và chụp lại ảnh hướng dẫn liên quan (`UC-10`, `UC-17`, `UC-09`, `UC-55`, `UC-26`, `UC-27`, `UC-16`; `BR-61`, `BR-09`, `MSG-015`, `MSG-022`). Đối chiếu với `docs/SPEC.md`, `rules.md`, mã nguồn `EmployeeValidator`, `BaseValidator`, `PermissionService`, `GuideController`, `viewdetailTicket.jsp`, `web/jsp/guide/employee.jsp` và các dòng con của Task 12.2 trong `task_tracker.md`; thay đổi thực tế lấy từ `git status`, `git log main..HEAD` và `git diff main` trên nhánh `fix/task-12.2-loi-hien-thi`.

## Danh sách lỗi

- [x] 🟡 `web/guide/contract/03-doc-dong.png`, `web/guide/product/04-chi-tiet.png` (và `web/guide/product/06-xoa.png`, `web/guide/product/07-xoa-bi-chan.png`)
  - Vi phạm: Phạm vi "File sửa" của Task 12.2 (`task_tracker.md` dòng 834) và quy tắc đầu Giai đoạn 12 (`task_tracker.md` dòng 806).
  - Mô tả: Task 12.2 yêu cầu rõ chụp lại `web/guide/contract/03-doc-dong.png` (*"khoanh số 4 phải thấy trọn 'Đã giao – chưa ký'"*), `web/guide/product/04-chi-tiet.png` và các ảnh khác nếu giao diện trong ảnh đổi. Hiện tại không có file `.png` nào được cập nhật trong `git status`; toàn bộ ảnh vẫn là bản cũ ngày `21/11/2026`. Mở xem trực quan xác nhận:
    - `web/guide/contract/03-doc-dong.png`: khoanh số 4 vẫn hiển thị `Nháp ...` (bị cắt mất `"Đã giao – chưa ký"`).
    - `web/guide/product/04-chi-tiet.png`: ô **Mô tả** vẫn còn dòng trống ở đầu/cuối và cột Trạng thái ở bảng **Hợp đồng sử dụng sản phẩm này** (khoanh số 6) vẫn gãy dòng `"Chưa hiệu / lực"`, `"Đang hiệu / lực"`.
    - `web/guide/product/06-xoa.png` và `web/guide/product/07-xoa-bi-chan.png` cũng chụp `viewdetailProduct.jsp` với ô **Mô tả** đang còn dòng trống đầu/cuối.
  - Gợi ý sửa: Dựng bản sao CSDL tạm từ `db/schema.sql` (chạy bước chuẩn bị `branch_info` ở đầu `tools/guide/shots/contract.mjs`), chạy app trên Tomcat riêng rồi chạy `node tools/guide/capture.mjs contract` (cập nhật `03-doc-dong.png`) và `node tools/guide/capture.mjs product` (cập nhật `04-chi-tiet.png`, `06-xoa.png`, `07-xoa-bi-chan.png`), mở kiểm tra trực quan từng ảnh sau khi chụp.
  - Bước Fix (01/12/2026): đã chụp lại cả 4 ảnh bằng `tools/guide/capture.mjs` (`contract --only 03`; `product --only 04`, `06`, `07`) trên Tomcat riêng cổng 8081, chụp ra thư mục tạm, xem từng ảnh rồi mới chép vào `web/guide/`.
    - **Chạy trên `poscs_db`, không phải CSDL tạm:** người dùng chọn cách này khi được hỏi (01/12/2026). `poscs_db` là bộ dữ liệu mẫu Task 10.6 dựng lại ngày 24/11 (Task 10.10). Các lượt chụp chỉ đăng nhập và mở trang; ảnh 07 bấm Xoá SP-0001 đúng như kịch bản, server từ chối, không xoá gì. App chạy khoảng 4 phút (23:48 → 23:52) nên lịch nhắc hạn (`NotificationScheduler`) có chạy một lượt trên `poscs_db`, như mỗi lần người dùng tự bật app.
    - Ảnh 03: khoanh số 4 hiện trọn "Đã giao – chưa ký" dưới nhãn Nháp; "Chuẩn bị hàng" ở dòng trên cũng nằm dưới nhãn Nháp. Ảnh 04: ô Mô tả hết dòng trống đầu và cuối, nhãn "Chưa hiệu lực" / "Đang hiệu lực" không gãy dòng. Ảnh 06, 07: ô Mô tả hết dòng trống.
    - Ảnh 03 lệch với các ảnh Hợp đồng còn lại ở hai chỗ, do dữ liệu mẫu tính ngày theo hôm dựng CSDL (ảnh cũ chụp trên bản dựng 21/11, `poscs_db` dựng 24/11): các ngày muộn hơn 3 ngày, và dòng chờ bàn giao ghi "13 ngày" (chữ vàng nâu) thay cho "6 ngày". Mục 2.2 của hướng dẫn không nhắc ngày hay số ngày cụ thể nên chữ vẫn khớp ảnh. Task 14.6 chụp lại các ảnh Hợp đồng trên một bản dựng mới.
    - Không chụp lại `contract/01-danh-sach.png`: vùng chụp chỉ có đầu trang và ô lọc, không có dòng bảng nên không đổi.
    - Cùng lượt chạy đã kiểm trên trang thật bằng một kịch bản chỉ đọc (không gửi form nào):
      - Danh sách hợp đồng ở khổ 1600 và 1920: chữ nhãn bước giao hàng rộng 116px, nằm trọn trong ô 173px và đứng dưới nhãn tiến độ.
      - Sales (`phamthutrang`) mở hồ sơ KH-0001, bấm mã TK-0002 thì sang `/ticket?action=view&id=2`, đúng phiếu đó.
      - Tổng hợp (`hoangthimai`) mở cùng hồ sơ: không có nút tab, không có khối `#tab-tickets`, không có link hay mã phiếu nào; tab Hợp đồng vẫn hiện.
      - Form thêm và sửa nhân viên: `0212345678` hiện "Số điện thoại không hợp lệ." ngay dưới ô; `0912345678` và `+84 912 345 678` không báo lỗi.
      - Trang Thông tin chi nhánh có nút "Hướng dẫn" trỏ `/guide?module=employee#thong-tin-chi-nhanh`, mở tab mới.
      - Hộp xoá ở danh sách phiếu ghi "Huỷ bỏ" / "Xoá phiếu".
    - Sau khi chép ảnh: `ant test` 2.442 test chạy, 0 fail, 0 error; 3 lớp tích hợp bỏ qua. `node --test` 37/37.

- [x] 🟢 `web/jsp/guide/customer.jsp` (dòng 155)
  - Vi phạm: Phạm vi "File sửa" của Task 12.2 (`docs/PROMPTS.md` Bước 1 Constraints / Checklist D).
  - Mô tả: File này không nằm trong dòng "File sửa" của Task 12.2. Nội dung sửa (*"Tổng hợp mở chi tiết thì không có ba nút này và không có tab Phiếu hỗ trợ kỹ thuật: vai này không vào được phân hệ Phiếu hỗ trợ."*) là **chính xác** và khớp với hành vi mới của `CustomerDetailController` / `viewcustomerdetail.jsp`, không đụng mục "Không đụng". Tuy nhiên cần xác nhận đã được người dùng đồng ý trước khi commit (hoặc ghi rõ trong báo cáo khi hỏi xác nhận).
  - Gợi ý sửa: Xác nhận với người dùng việc giữ thay đổi ở `web/jsp/guide/customer.jsp` trong Task 12.2; nếu người dùng đồng ý thì giữ nguyên và ghi nhận ở mục `*Đã hoàn thành:*`.
  - Bước Fix (01/12/2026): người dùng đã đồng ý ngay ở bước Code. Dev dừng hỏi riêng về file này vì nó nằm ngoài "File sửa", người dùng chọn "Sửa câu đó" (01/12/2026). Giữ nguyên thay đổi; sẽ ghi vào dòng *Đã hoàn thành* của Task 12.2 ở bước Commit.

## Chi tiết kiểm tra

### A. Đối chiếu nghiệp vụ (UC-10, UC-17, UC-09, UC-55, UC-26, UC-27, UC-16; BR-61, BR-09, MSG-015, MSG-022)

| Hạng mục | Kết quả |
|---|---|
| `web/jsp/sale/listcontract.jsp` (`.delivery-tag`, dòng 221 & 691) | Đạt (mã nguồn). Đổi `.delivery-tag` từ `display: inline-flex` sang `display: flex`, tách thành khối riêng nằm dưới `.progress-pill` trong cột Tiến độ (12% của bảng `min-width: 1440px`, bề rộng nội dung ~157px ở màn 1600 và ~178px ở màn 1920, đủ chứa trọn nhãn `"Đã giao – chưa ký"` ~130–135px mà không bị `text-overflow: ellipsis` cắt thành `"..."`). Chưa chụp lại ảnh `03-doc-dong.png` (xem mục 🟡). |
| `web/jsp/technical/viewdetailProduct.jsp` (dòng 125 & 230) | Đạt (mã nguồn). `.status-pill` đã thêm `white-space: nowrap;` tránh gãy dòng `"Chưa hiệu / lực"` và `"Đang hiệu / lực"` trong `.mini-table`. Ô Mô tả `.view-value.multiline` đã gom `<c:choose>...</c:choose>` lên cùng một dòng với thẻ `<div>`, triệt tiêu dòng trống đầu/cuối do `white-space: pre-line` mà vẫn giữ xuống dòng của nội dung người dùng nhập. Chưa chụp lại ảnh `04-chi-tiet.png` (xem mục 🟡). |
| `src/java/poscs/controller/CustomerDetailController.java` (dòng 130–136) & `web/jsp/sale/viewcustomerdetail.jsp` (dòng 428–432, 469–494) | Đạt. Controller kiểm tra quyền qua `getPermissionService().canViewTickets(currentUser)`, đặt cờ `canViewTickets` và chỉ gọi `ticketDAO.findByEnterpriseId(id)` + nạp `ticketList` khi có quyền (vai Tổng hợp không truy vấn và không nhận dữ liệu phiếu). Trên JSP, cả nút tab lẫn nội dung `#tab-tickets` đều bọc trong `<c:if test="${canViewTickets}">` (tab `Hợp đồng` giữ `active` mặc định). Link mã phiếu đổi từ `ticketDetail.jsp?id=` (404) sang `${pageContext.request.contextPath}/ticket?action=view&id=${ticket.ticketId}` khớp toàn bộ hệ thống; `git grep ticketDetail` không còn vết lỗi ở `web/` hay `src/`. |
| `web/jsp/admin/addEmployee.jsp` (dòng 323–327) & `web/jsp/admin/updateEmployee.jsp` (dòng 322–326) | Đạt. Hàm `isValidPhone(value)` ở cả hai trang giống hệt nhau và khớp 1-1 với `EmployeeValidator.normalizePhone` + `BaseValidator.PHONE_VN`: bỏ `[ \t\n\x0B\f\r.-]` (trùng khít `\s` của Java, không bỏ nhầm `\u00A0`), đổi đầu `+84` thành `0`, kiểm `p === '' \|\| /^0[35789][0-9]{8}$/.test(p)`. Số như `0212345678` bị chặn ngay trong `validateForm()` và hiện `#err-phone` (*"Số điện thoại không hợp lệ."* — khớp nguyên văn `MSG-015`). |
| `web/jsp/admin/branchInfo.jsp` (dòng 36 & 84–86) | Đạt. Bổ sung `.page-top` dồn phải và nút `.guide-btn` (`target="_blank" rel="noopener"`, biểu tượng `fa-circle-question`, `title` đồng bộ các trang admin khác) trỏ `${pageContext.request.contextPath}/guide?module=employee#thong-tin-chi-nhanh`. Đã xác minh `.guide-btn` có sẵn trong `web/css/appshell.css` (dòng 301–307), `/guide?module=employee` có trong `GuideController.java` (dòng 37), và neo `#thong-tin-chi-nhanh` tồn tại tại `web/jsp/guide/employee.jsp` (dòng 241). |
| `web/jsp/customersupport/listTicket.jsp` (dòng 404–405) | Đạt. Hai nút chân hộp thoại xoá đổi từ `Hủy` / `Xóa phiếu` thành `Huỷ bỏ` / `Xoá phiếu`, khớp nguyên văn `web/jsp/customersupport/viewdetailTicket.jsp` (dòng 429–430). Form xoá vẫn gửi POST kèm `csrfToken`. |

### B & C. Bảo mật, an toàn đầu vào & quy chuẩn (§3–§4)

- **An toàn đầu vào & bảo mật:** Chốt chặn ẩn phiếu đối với vai Tổng hợp được thực thi từ phía máy chủ (`CustomerDetailController` không gọi `ticketDAO` và không gán `ticketList` khi `canViewTickets == false`), không chỉ ẩn UI. Mọi giá trị in ra JSP trong phần sửa đều dùng `${fn:escapeXml(...)}` hoặc chuỗi tĩnh; link mở tab mới ở `branchInfo.jsp` có `rel="noopener"`; form ghi/xoá giữ nguyên CSRF token. Đã quét `git diff main` không có mật khẩu, secret hay mã `javax.*` / `printStackTrace()` / `// TODO`.
- **Quy chuẩn (§3–§4):** Phân quyền qua `PermissionService.canViewTickets(currentUser)`, không rải `if (role == ...)` trong controller; không đổi chữ ký public API; `CustomerDetailController.doGet()` dài 40 dòng (≤ 40), file dài 152 dòng (≤ 250). Toàn bộ 11 file text sửa/tạo mới đều hợp lệ UTF-8 strict không BOM.

### D, E & F. Phạm vi, Kiểm thử & Tiêu chí "Xong khi"

- **Nhánh & Git:** Đang ở đúng nhánh `fix/task-12.2-loi-hien-thi`, tách từ `921746a` (`main`); `git log main..HEAD` rỗng (chưa commit bước Code); Task 12.2 trong `task_tracker.md` vẫn giữ `[ ]`.
- **Không đụng:** `git diff main -- src/java/poscs/dao/ContractDAO.java src/java/poscs/service/PermissionService.java src/java/poscs/validator/EmployeeValidator.java` hoàn toàn rỗng — không đụng bất kỳ file nào ở mục "Không đụng".
- **Kiểm thử:**
  - `test/poscs/controller/CustomerDetailControllerTest.java`: `git diff main -- test/` chỉ có dòng thêm (`+46 / -0`), không sửa hay xoá test cũ. 2 test mới (`detail_sales_canViewTickets_loadsTicketList`, `detail_general_cannotViewTickets_doesNotLoadTicketList`) đi đúng nhánh mục tiêu và kiểm chặt cả `canViewTickets`, `ticketList`, lẫn `verify(ticketDAO, never()).findByEnterpriseId(anyInt())`.
  - `test/js/sdt-nhan-vien.test.js`: 6 test Node cắt nguyên văn hàm `isValidPhone` từ cả `addEmployee.jsp` và `updateEmployee.jsp` chạy trong `vm`, phủ đủ mọi ca hợp lệ/không hợp lệ đối chiếu `EmployeeValidatorTest` cùng ca `0212345678`, `02438221234` và khoảng trắng không ngắt `\u00A0`.
  - Tự chạy `ant test`: **2.439 pass / 0 fail / 0 error / 3 skipped** (`BUILD SUCCESSFUL`). Tự chạy `node --test 'test/js/**/*.test.js'`: **37 pass / 0 fail**.
- **Tiêu chí "Xong khi":**
  1. Danh sách hợp đồng hiện trọn `"Đã giao – chưa ký"` dưới nhãn Nháp ở khổ 1600 và 1920 → **Chưa hoàn tất kiểm chứng ảnh** (CSS đúng nhưng `web/guide/contract/03-doc-dong.png` chưa chụp lại — mục 🟡).
  2. Bấm mã phiếu ở hồ sơ khách mở đúng phiếu → **Đạt** (`/ticket?action=view&id=${ticket.ticketId}`).
  3. Đăng nhập vai Tổng hợp không thấy phiếu trong hồ sơ khách → **Đạt** (server + JSP + unit test).
  4. Form nhân viên báo lỗi SĐT ngay trên trình duyệt với số `0212345678` → **Đạt** (`isValidPhone` + `validateForm` + `#err-phone` MSG-015 + `test/js/sdt-nhan-vien.test.js`).

## Ghi chú ngoài phạm vi & Bước Commit

- **Diff kế hoạch có sẵn trong `task_tracker.md` (ngoài phạm vi Task 12.2):** Tương tự ghi chú ở `docs/qa/Task-12.1.md`, `task_tracker.md` đang mang sẵn thay đổi kế hoạch chưa commit (`+144 / -3`: cập nhật Quyết định 14–15, thêm Quyết định 19, Giai đoạn 14 và ghi chú ở Giai đoạn 13; Task 12.2 vẫn giữ `[ ]`). Trước khi `git add task_tracker.md` ở bước `commit 12.2`, cần xác nhận với người dùng có giữ riêng hay gộp cùng commit Task 12.2.
- **Quy ước xuống dòng (EOL):** 8 file đang sửa (`CustomerDetailController.java`, `CustomerDetailControllerTest.java`, `branchInfo.jsp`, `listTicket.jsp`, `customer.jsp`, `listcontract.jsp`, `viewcustomerdetail.jsp`, `viewdetailProduct.jsp`) hiện lưu LF trên bản làm việc Windows trong khi repo cấu hình autocrlf (Git cảnh báo `LF will be replaced by CRLF`); không ảnh hưởng chức năng hay diff nội dung.
- **Bản Word hướng dẫn (`docs/Report6_HuongDanSuDung.docx`):** Không thuộc "File sửa" của Task 12.2; ảnh mới và câu sửa ở `web/jsp/guide/customer.jsp` sẽ được đồng bộ vào bản Word khi xuất lại ở Task 14.6.
