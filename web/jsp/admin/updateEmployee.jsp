<%@page contentType="text/html; charset=UTF-8" pageEncoding="UTF-8"%>
<%@taglib prefix="c" uri="jakarta.tags.core"%>
<%@taglib prefix="fn" uri="jakarta.tags.functions"%>
<%--
    Servlet cần đặt các request attribute sau trước khi forward tới trang này:
      - employee       : poscs.model.User (đã kèm .role, .department, .address.district nếu có)
      - roleList       : List<poscs.model.Role>
      - departmentList : List<poscs.model.Department>
      - provinceList   : List<poscs.model.Province>
--%>
<!DOCTYPE html>
<html lang="vi">
<head>
    <meta charset="UTF-8">
    <meta http-equiv="Content-Type" content="text/html; charset=UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Sửa nhân viên - POSCS Portal</title>
    <link rel="icon" type="image/png" href="${pageContext.request.contextPath}/img/favicon.png">

    <link href="https://fonts.googleapis.com/css2?family=Inter:wght@300;400;500;600;700&display=swap" rel="stylesheet">
    <link href="https://cdn.jsdelivr.net/npm/bootstrap@5.3.0/dist/css/bootstrap.min.css" rel="stylesheet">
    <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.4.0/css/all.min.css">
    <link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/flatpickr/dist/flatpickr.min.css">
    <link rel="stylesheet" href="${pageContext.request.contextPath}/css/appshell.css">

    <style>
        .page-container { max-width: 900px; margin: 32px auto; padding: 0 20px 32px; }
        .back-link { display: inline-flex; align-items: center; gap: 6px; color: #6b7280; font-size: 0.87rem; font-weight: 600; text-decoration: none; margin-bottom: 16px; }
        .back-link:hover { color: var(--primary-dark); }
        /* Hàng trên cùng: link quay lại bên trái, nút Hướng dẫn bên phải. */
        .page-top { display: flex; justify-content: space-between; align-items: center; gap: 12px; margin-bottom: 16px; flex-wrap: wrap; }
        .page-top .back-link { margin-bottom: 0; }
        .form-card { background: #fff; border-radius: 20px; overflow: hidden; box-shadow: 0 15px 40px rgba(0,40,80,0.12); }
        .form-banner { background: linear-gradient(120deg, var(--primary-dark), var(--primary), var(--primary-light)); padding: 30px 34px 24px; color: #fff; }
        .form-banner h3 { font-weight: 700; margin: 0 0 4px; }
        .form-banner p { margin: 0; opacity: 0.85; font-size: 0.88rem; }
        .form-body { padding: 24px 28px 28px; }

        .section-header { display: flex; justify-content: space-between; align-items: center; margin: 24px 0 16px; padding-bottom: 10px; border-bottom: 1.5px solid #eef2f6; }
        .section-header:first-of-type { margin-top: 0; }
        .section-header h5 { font-weight: 700; color: var(--primary-dark); font-size: 0.98rem; margin: 0; }

        .field-row { margin-bottom: 18px; }
        .field-row label { font-size: 0.75rem; font-weight: 600; color: #6b7280; text-transform: uppercase; letter-spacing: .3px; margin-bottom: 6px; display: block; }
        .field-row label .req { color: var(--danger); }
        /* Chú thích trong nhãn giữ chữ thường, không ăn text-transform của nhãn. */
        .field-row label .label-note { text-transform: none; font-weight: 400; letter-spacing: normal; }
        .form-control, .form-select { padding: 0.6rem 0.9rem; border-radius: 10px; border: 1px solid #e5e7eb; background-color: #f9fafb; font-size: 0.9rem; }
        .form-control:focus, .form-select:focus { background-color: #ffffff; border-color: var(--primary-light); box-shadow: 0 0 0 4px rgba(15,158,219,0.15); }
        .error-text { color: var(--danger); font-size: 12px; margin-top: 5px; display: none; }

        <%-- .prov-pop/.prov-panel/.prov-row/.prov-actions/.mine-tag đã có sẵn ở
             appshell.css (dùng chung với Dashboard/danh sách KH/HĐ) -- chỉ khai
             báo thêm phần riêng của trang này: nút mở popover và ghi chú "đã
             giao cho ai" (hai thứ đó mỗi trang có hình thức khác nhau). --%>
        .emp-prov-pop { display: block; }
        .emp-prov-toggle {
            width: 100%; background: #f9fafb; border: 1px solid #e5e7eb; border-radius: 10px;
            padding: 0.6rem 0.9rem; font-size: 0.9rem; color: #374151; font-weight: 500;
        }
        .emp-prov-toggle:hover, .emp-prov-toggle:focus { border-color: var(--primary-light); outline: none; }
        /* Dòng tỉnh trong bảng chọn cũng là <label> nằm trong .field-row, nên ăn
           luôn kiểu nhãn ô nhập ở trên (chữ HOA, cỡ nhỏ, xám, display:block):
           tên tỉnh viết hoa, tên người đang cầm rớt xuống dòng. Trả lại đúng
           kiểu .prov-row của appshell.css. */
        .field-row label.prov-row {
            display: flex; align-items: center; gap: 8px; margin-bottom: 0;
            padding: 5px 2px; font-size: 0.85rem; font-weight: 400; color: #374151;
            text-transform: none; letter-spacing: normal;
        }
        .prov-row.is-locked, .field-row label.prov-row.is-locked { color: #9ca3af; cursor: not-allowed; }
        .province-holder-note { margin-left: auto; color: var(--danger); font-size: 0.72rem; white-space: nowrap; }

        .action-bar { display: flex; gap: 12px; margin-top: 28px; justify-content: flex-end; border-top: 1.5px solid #eef2f6; padding-top: 22px; }
        .btn-primary { background: linear-gradient(120deg, var(--primary), var(--primary-light)); border: none; border-radius: 10px; padding: 0.6rem 1.4rem; font-weight: 600; font-size: 0.9rem; box-shadow: 0 6px 16px rgba(5,104,166,0.3); }
        .btn-primary:hover { background: linear-gradient(120deg, var(--primary-dark), var(--primary)); }
        .btn-cancel { background: #fff; border: 1.5px solid #e5e7eb; color: #6b7280; border-radius: 10px; padding: 0.6rem 1.4rem; font-weight: 600; font-size: 0.9rem; text-decoration: none; display: inline-flex; align-items: center; }
        .btn-cancel:hover { background: #f3f4f6; color: #6b7280; }

        @media (max-width: 768px) { .form-body { padding: 20px 18px 22px; } }
    </style>
</head>
<body>

    <%@ include file="/jsp/common/topbar.jsp" %>
    <div class="app-shell">
        <c:set var="activeNav" value="employee" scope="request"/>
        <%@ include file="/jsp/common/sidebar.jsp" %>
        <div class="main-content">

    <div class="page-container">
        <div class="page-top">
            <a href="${pageContext.request.contextPath}/employee?action=view&id=${employee.userId}" class="back-link"><i class="fa-solid fa-arrow-left"></i> Quay lại thông tin nhân viên</a>
            <a href="${pageContext.request.contextPath}/guide?module=employee#sua" target="_blank" rel="noopener" class="guide-btn" title="Mở hướng dẫn sử dụng ở tab mới"><i class="fa-regular fa-circle-question"></i> Hướng dẫn</a>
        </div>
        <div class="form-card">
            <div class="form-banner">
                <h3><i class="fa-solid fa-user-pen me-2"></i>Sửa thông tin nhân viên</h3>
                <p><c:out value="${employee.fullName}"/> &middot; NV-<c:out value="${employee.userId}"/></p>
            </div>
            <div class="form-body">

                <c:if test="${not empty param.error}">
                    <div class="alert alert-danger py-2 px-3 mb-4" style="font-size: 0.9rem; border-radius: 12px;">
                        <c:choose>
                            <c:when test="${param.error == 'invalid'}">Vui lòng nhập đầy đủ và đúng định dạng các trường bắt buộc.</c:when>
                            <c:when test="${param.error == 'duplicate_phone'}">Số điện thoại này đã được sử dụng bởi tài khoản khác.</c:when>
                            <c:when test="${param.error == 'duplicate_citizen'}">Số CCCD/CMND này đã được sử dụng bởi tài khoản khác.</c:when>
                            <c:when test="${param.error == 'province_taken'}">Chưa lưu gì: có tỉnh trong ô Địa bàn phụ trách đang do người khác cầm (có thể vừa được giao ở một tab khác). Chọn lại địa bàn rồi lưu lại.</c:when>
                            <c:when test="${param.error == 'province_not_saved'}">Thông tin nhân viên đã lưu, nhưng địa bàn thì chưa: có tỉnh vừa được giao cho người khác. Chọn lại địa bàn rồi bấm Lưu thay đổi.</c:when>
                            <c:when test="${param.error == 'update_failed'}">Không thể cập nhật nhân viên. Vui lòng thử lại.</c:when>
                            <c:otherwise>Đã có lỗi xảy ra. Vui lòng thử lại.</c:otherwise>
                        </c:choose>
                    </div>
                </c:if>

                <form id="updateEmployeeForm" action="${pageContext.request.contextPath}/employee" method="POST" onsubmit="return validateForm();">
                    <input type="hidden" name="csrfToken" value="${csrfToken}">
                    <input type="hidden" name="action" value="update">
                    <input type="hidden" name="userId" value="${employee.userId}">

                    <!-- ===== Thông tin công việc ===== -->
                    <div class="section-header"><h5>Thông tin công việc</h5></div>
                    <div class="row">
                        <div class="col-md-6 field-row">
                            <label for="username">Tên đăng nhập <span class="label-note">(hệ thống tự sinh, không sửa được)</span></label>
                            <input type="text" class="form-control" id="username" value="${fn:escapeXml(employee.username)}" disabled readonly>
                        </div>
                        <div class="col-md-6 field-row">
                            <label for="department">Phòng ban <span class="req">*</span></label>
                            <select class="form-select" id="department" name="departmentId">
                                <c:forEach var="d" items="${departmentList}">
                                    <option value="${d.departmentId}" ${d.departmentId == employee.departmentId ? 'selected' : ''}>${fn:escapeXml(d.departmentName)}</option>
                                </c:forEach>
                            </select>
                            <span class="error-text" id="err-department">Vui lòng chọn phòng ban.</span>
                        </div>
                        <div class="col-md-6 field-row">
                            <label for="roleId">Vai trò <span class="req">*</span></label>
                            <select class="form-select" id="roleId" name="roleId">
                                <c:forEach var="r" items="${roleList}">
                                    <option value="${r.roleId}" ${r.roleId == employee.roleId ? 'selected' : ''}>${fn:escapeXml(r.roleName)}</option>
                                </c:forEach>
                            </select>
                            <span class="error-text" id="err-roleId">Vui lòng chọn vai trò.</span>
                        </div>
                        <div class="col-md-6 field-row">
                            <label for="hireDate">Ngày vào làm <span class="req">*</span></label>
                            <input type="date" class="form-control" id="hireDate" name="hireDate" value="${employee.hireDate}">
                            <span class="error-text" id="err-hireDate">Vui lòng chọn ngày vào làm.</span>
                        </div>
                        <%--
                          Địa bàn phụ trách: những tỉnh người này trực tiếp cầm.
                          Gói vào popover (.prov-pop/.prov-panel/.prov-row dùng
                          chung với Dashboard/danh sách KH/HĐ ở appshell.css) --
                          bày thẳng 34 dòng ra trang làm form dài lê thê. Đổ CẢ
                          tỉnh đã có người khác cầm vào bảng (khác trước -- xem
                          EmployeeDAO.findAllProvincesWithHolder), kèm tên người
                          đang giữ, rồi khoá đúng checkbox đó -- để Admin thấy
                          NGAY vì sao không chọn được, thay vì tỉnh lặng lẽ biến
                          mất khỏi ô chọn. Khách hàng chốt "một tỉnh một người"
                          và CSDL cũng ràng buộc bằng UNIQUE.

                          CHỈ điền cho tầng lá. Địa bàn của quản lý vùng không
                          nhập tay mà suy ra bằng cách gộp địa bàn của cấp dưới
                          (xem EmployeeDAO.findProvincesManagedBy) -- nhập cả
                          hai tầng là tạo hai nguồn sự thật rồi có ngày lệch nhau.
                        --%>
                        <div class="col-12 field-row">
                            <label>Địa bàn phụ trách <span class="text-muted" style="text-transform: none; font-weight: 400;">(tỉnh đã có người khác cầm sẽ hiện tên người đó và không chọn được)</span></label>
                            <div class="prov-pop emp-prov-pop" data-prov-pop>
                                <button type="button" class="emp-prov-toggle" data-popover-toggle aria-expanded="false" aria-controls="empProvincePanel">
                                    <i class="fa-solid fa-location-dot" style="color:#9ca3af;"></i>
                                    <span id="empProvinceLabel">Chưa chọn tỉnh nào</span>
                                    <i class="fa-solid fa-chevron-down"></i>
                                </button>
                                <div class="prov-panel" id="empProvincePanel" data-popover-panel>
                                    <div class="prov-actions">
                                        <button type="button" id="empProvinceClear">Bỏ hết</button>
                                    </div>
                                    <c:forEach var="p" items="${allProvinceAssignments}">
                                        <c:set var="isMine" value="${p.holderUserId != null && p.holderUserId == employee.userId}"/>
                                        <c:set var="isOthers" value="${p.holderUserId != null && !isMine}"/>
                                        <label class="prov-row${isMine ? ' mine' : ''}${isOthers ? ' is-locked' : ''}">
                                            <input type="checkbox" name="provinceIds" value="${p.provinceId}" ${isMine ? 'checked' : ''} ${isOthers ? 'disabled' : ''}>
                                            <span><c:choose><c:when test="${isMine}"><strong>${fn:escapeXml(p.provinceName)}</strong></c:when><c:otherwise>${fn:escapeXml(p.provinceName)}</c:otherwise></c:choose></span>
                                            <c:if test="${isMine}"><span class="mine-tag">của người này</span></c:if>
                                            <c:if test="${isOthers}"><span class="province-holder-note">${fn:escapeXml(p.holderName)}</span></c:if>
                                        </label>
                                    </c:forEach>
                                </div>
                            </div>
                        </div>
                    </div>

                    <!-- ===== Thông tin cá nhân ===== -->
                    <div class="section-header"><h5>Thông tin cá nhân</h5></div>
                    <div class="row">
                        <div class="col-md-4 field-row">
                            <label for="lastName">Họ <span class="req">*</span></label>
                            <input type="text" class="form-control" id="lastName" name="lastName" value="${fn:escapeXml(employee.lastName)}">
                            <span class="error-text" id="err-lastName">Trường này không được để trống.</span>
                        </div>
                        <div class="col-md-4 field-row">
                            <label for="middleName">Tên đệm</label>
                            <input type="text" class="form-control" id="middleName" name="middleName" value="${fn:escapeXml(employee.middleName)}">
                        </div>
                        <div class="col-md-4 field-row">
                            <label for="firstName">Tên <span class="req">*</span></label>
                            <input type="text" class="form-control" id="firstName" name="firstName" value="${fn:escapeXml(employee.firstName)}">
                            <span class="error-text" id="err-firstName">Trường này không được để trống.</span>
                        </div>

                        <div class="col-12">
                            <small class="text-muted">Giới tính, ngày sinh, CCCD/CMND, số điện thoại có thể để trống — nhân viên sẽ tự bổ sung khi đăng nhập lần đầu.</small>
                        </div>
                        <div class="col-md-4 field-row">
                            <label for="gender">Giới tính</label>
                            <select class="form-select" id="gender" name="gender">
                                <option value="" ${employee.gender == null ? 'selected' : ''}>-- Để nhân viên tự chọn --</option>
                                <option value="Nam" ${employee.gender == 'Nam' ? 'selected' : ''}>Nam</option>
                                <option value="Nữ" ${employee.gender == 'Nữ' ? 'selected' : ''}>Nữ</option>
                                <option value="Khác" ${employee.gender == 'Khác' ? 'selected' : ''}>Khác</option>
                            </select>
                        </div>
                        <div class="col-md-4 field-row">
                            <label for="dateOfBirth">Ngày sinh</label>
                            <input type="date" class="form-control" id="dateOfBirth" name="dateOfBirth" value="${employee.dateOfBirth}">
                            <span class="error-text" id="err-dateOfBirth">Ngày sinh phải là một ngày hợp lệ trong quá khứ.</span>
                        </div>
                        <div class="col-md-4 field-row">
                            <label for="citizenId">Số CCCD/CMND</label>
                            <input type="text" class="form-control" id="citizenId" name="citizenId" value="${fn:escapeXml(employee.citizenId)}">
                        </div>

                        <div class="col-md-6 field-row">
                            <label for="phone">Số điện thoại</label>
                            <input type="tel" class="form-control" id="phone" name="phone" value="${fn:escapeXml(employee.phone)}">
                            <span class="error-text" id="err-phone">Số điện thoại không hợp lệ.</span>
                        </div>
                        <div class="col-md-6 field-row">
                            <label for="personalEmail">Email cá nhân <span class="req">*</span> <span class="text-muted" style="text-transform:none; font-weight:400;">(dùng để gửi tài khoản)</span></label>
                            <input type="email" class="form-control" id="personalEmail" name="personalEmail" value="${fn:escapeXml(employee.personalEmail)}">
                            <span class="error-text" id="err-personalEmail">Vui lòng nhập email cá nhân hợp lệ.</span>
                        </div>
                    </div>

                    <!-- ===== Địa chỉ ===== -->
                    <div class="section-header"><h5>Địa chỉ <span class="text-muted" style="text-transform:none; font-weight:400; font-size:0.78rem;">(không bắt buộc)</span></h5></div>
                    <div class="row">
                        <div class="col-md-6 field-row">
                            <label for="province">Tỉnh / Thành phố</label>
                            <select class="form-select" id="province" name="provinceId">
                                <option value="">-- Chọn tỉnh / thành phố --</option>
                                <c:forEach var="prov" items="${provinceList}">
                                    <option value="${prov.provinceId}" ${employee.address != null && employee.address.district != null && prov.provinceId == employee.address.district.provinceId ? 'selected' : ''}>${fn:escapeXml(prov.shortName)}</option>
                                </c:forEach>
                            </select>
                        </div>
                        <div class="col-md-6 field-row">
                            <label for="district">Xã / Phường</label>
                            <select class="form-select" id="district" name="districtId">
                                <c:choose>
                                    <c:when test="${employee.address != null && employee.address.district != null}">
                                        <option value="${employee.address.districtId}" selected>${fn:escapeXml(employee.address.district.shortName)}</option>
                                    </c:when>
                                    <c:otherwise>
                                        <option value="">-- Chọn tỉnh / thành phố trước --</option>
                                    </c:otherwise>
                                </c:choose>
                            </select>
                        </div>
                        <div class="col-12 field-row">
                            <label for="addressDetail">Địa chỉ chi tiết</label>
                            <input type="text" class="form-control" id="addressDetail" name="addressDetail" value="${fn:escapeXml(employee.address != null ? employee.address.streetAndLocalName : '')}">
                        </div>
                    </div>

                    <!-- ===== Action buttons ===== -->
                    <div class="action-bar">
                        <a href="${pageContext.request.contextPath}/employee?action=view&id=${employee.userId}" class="btn-cancel">Hủy</a>
                        <button type="submit" class="btn-primary"><i class="fa-solid fa-check me-1"></i> Lưu thay đổi</button>
                    </div>
                </form>
            </div>
        </div>
    </div>

        </div>
    </div>

    <script src="https://cdn.jsdelivr.net/npm/bootstrap@5.3.0/dist/js/bootstrap.bundle.min.js"></script>
    <script src="https://cdn.jsdelivr.net/npm/flatpickr"></script>
    <script>
        // allowInput: true để vẫn gõ tay được như input thường; attachDateMask chỉ
        // cho gõ chữ số (không gõ được chữ cái) và tự chèn "/", tối đa 8 chữ số
        // (ddmmyyyy) nên không gõ được năm quá 4 chữ số.
        function attachDateMask(input) {
            if (!input) { return; }
            input.addEventListener('input', function () {
                var digits = input.value.replace(/\D/g, '').slice(0, 8);
                var parts = [];
                if (digits.length > 0) { parts.push(digits.slice(0, 2)); }
                if (digits.length > 2) { parts.push(digits.slice(2, 4)); }
                if (digits.length > 4) { parts.push(digits.slice(4, 8)); }
                input.value = parts.join('/');
            });
        }
        var dateFieldOptions = { dateFormat: 'Y-m-d', altInput: true, altFormat: 'd/m/Y', allowInput: true, minDate: '1900-01-01' };
        var dobPicker = flatpickr(document.getElementById('dateOfBirth'), Object.assign({}, dateFieldOptions, { maxDate: 'today' }));
        var hireDatePicker = flatpickr(document.getElementById('hireDate'), dateFieldOptions);
        [dobPicker, hireDatePicker].forEach(function (picker) {
            attachDateMask(picker.altInput);
            if (picker.altInput) { picker.altInput.placeholder = 'dd/mm/yyyy'; }
        });

        // BR-09: cùng luật với server, để số sai bị báo ngay ở ô (MSG-015) thay vì
        // gửi đi rồi nhận câu lỗi chung. Như EmployeeValidator.normalizePhone: bỏ
        // khoảng trắng, dấu chấm, gạch ngang, đầu +84 đổi thành 0; rồi khớp
        // BaseValidator.PHONE_VN (di động 10 số, đầu 03/05/07/08/09). Chỉ toàn
        // khoảng trắng thì server coi là để trống (ô không bắt buộc).
        function isValidPhone(value) {
            var p = value.replace(/[ \t\n\x0B\f\r.-]/g, '');
            if (p.indexOf('+84') === 0) { p = '0' + p.substring(3); }
            return p === '' || /^0[35789][0-9]{8}$/.test(p);
        }
        function isValidEmail(value) { return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value); }

        // ===== Popover "Địa bàn phụ trách" =====
        // Mở/đóng/tự neo đã có sẵn (wirePopover trong appshell.js, gắn qua
        // data-prov-pop/data-popover-toggle/data-popover-panel). Phần riêng ở
        // đây chỉ là hai việc appshell.js không biết: đếm để hiện lên nút, và
        // "Bỏ hết" -- KHÔNG dùng data-prov-none có sẵn vì nó tìm
        // input[name="provinceId"] (số ít, dành cho ô lọc), còn ở đây tên
        // trường là "provinceIds" (số nhiều, EmployeeController đọc bằng
        // getParameterValues) nên phải tự viết.
        (function () {
            var label = document.getElementById('empProvinceLabel');
            var boxes = document.querySelectorAll('#empProvincePanel input[name="provinceIds"]');
            function updateLabel() {
                var checked = 0;
                boxes.forEach(function (b) { if (b.checked) { checked++; } });
                label.textContent = checked === 0 ? 'Chưa chọn tỉnh nào'
                        : (checked === 1 ? '1 tỉnh đang chọn' : checked + ' tỉnh đang chọn');
            }
            boxes.forEach(function (b) { b.addEventListener('change', updateLabel); });
            var clearBtn = document.getElementById('empProvinceClear');
            if (clearBtn) {
                clearBtn.addEventListener('click', function () {
                    boxes.forEach(function (b) { if (!b.disabled) { b.checked = false; } });
                    updateLabel();
                });
            }
            updateLabel();
        })();

        var contextPath = '${pageContext.request.contextPath}';
        var districtSelect = document.getElementById('district');
        var initialDistrictValue = districtSelect.value;

        function escapeHtml(value) {
            var div = document.createElement('div');
            div.textContent = value;
            return div.innerHTML;
        }

        function loadWards(provinceId, keepValue) {
            if (!provinceId) {
                districtSelect.innerHTML = '<option value="">-- Chọn tỉnh / thành phố trước --</option>';
                return;
            }
            districtSelect.innerHTML = '<option value="">Đang tải...</option>';
            fetch(contextPath + '/address/wards?provinceId=' + encodeURIComponent(provinceId))
                .then(function (res) { return res.json(); })
                .then(function (wards) {
                    var html = '<option value="">-- Chọn xã / phường --</option>';
                    wards.forEach(function (w) {
                        var selected = keepValue && String(w.id) === String(keepValue) ? ' selected' : '';
                        html += '<option value="' + w.id + '"' + selected + '>' + escapeHtml(w.name) + '</option>';
                    });
                    districtSelect.innerHTML = html;
                })
                .catch(function () {
                    districtSelect.innerHTML = '<option value="">Không tải được danh sách xã/phường</option>';
                });
        }
        document.getElementById('province').addEventListener('change', function () { loadWards(this.value, null); });
        if (document.getElementById('province').value) {
            loadWards(document.getElementById('province').value, initialDistrictValue);
        }

        function validateForm() {
            var valid = true;
            document.querySelectorAll('.error-text').forEach(function (el) { el.style.display = 'none'; });

            var requiredIds = ['lastName', 'firstName', 'department', 'roleId', 'hireDate', 'personalEmail'];
            requiredIds.forEach(function (id) {
                var el = document.getElementById(id);
                if (!el.value.trim()) {
                    var err = document.getElementById('err-' + id);
                    if (err) { err.style.display = 'block'; }
                    valid = false;
                }
            });

            var dob = document.getElementById('dateOfBirth');
            if (dob.value && new Date(dob.value) >= new Date()) {
                document.getElementById('err-dateOfBirth').style.display = 'block';
                valid = false;
            }

            var phone = document.getElementById('phone');
            if (phone.value && !isValidPhone(phone.value)) {
                document.getElementById('err-phone').style.display = 'block';
                valid = false;
            }

            var personalEmail = document.getElementById('personalEmail');
            if (!isValidEmail(personalEmail.value)) {
                document.getElementById('err-personalEmail').style.display = 'block';
                valid = false;
            }

            return valid;
        }
    </script>
    <script src="${pageContext.request.contextPath}/js/appshell.js"></script>
</body>
</html>
