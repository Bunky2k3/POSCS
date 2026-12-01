/*
 * Test cho hàm isValidPhone ở hai form nhân viên:
 * web/jsp/admin/addEmployee.jsp và web/jsp/admin/updateEmployee.jsp.
 *
 * LUẬT (BR-09, Task 12.2): trình duyệt kiểm ĐÚNG luật mà server kiểm, tức
 * EmployeeValidator.normalizePhone (bỏ khoảng trắng, dấu chấm, gạch ngang; đầu
 * +84 đổi thành 0) rồi BaseValidator.PHONE_VN (^0[35789]\d{8}$). Trước đó
 * trình duyệt cho qua mọi số 10-11 chữ số bắt đầu bằng 0 hoặc +84 (vd. số máy
 * bàn 0212345678), gửi đi rồi server mới từ chối bằng một câu lỗi chung ở đầu
 * form thay vì MSG-015 ngay dưới ô.
 *
 * CÁCH CHẠY:  node --test test/js/
 * Hàm nằm trong <script> của JSP chứ không ở file .js riêng, nên test cắt
 * NGUYÊN VĂN hàm ra khỏi từng JSP rồi chạy trong vm: kiểm chính mã trang đang
 * dùng, không phải một bản chép. Các ca lấy theo EmployeeValidatorTest
 * (testPhone_validFormats, testPhone_invalidFormats) để hai bên không lệch.
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const ADMIN = path.join(__dirname, '..', '..', 'web', 'jsp', 'admin');
const CAC_FORM = ['addEmployee.jsp', 'updateEmployee.jsp'];

/** Cắt "function isValidPhone(...) { ... }" khỏi nội dung JSP, đếm ngoặc nhọn tới khi khép. */
function catHam(noiDung) {
    const batDau = noiDung.indexOf('function isValidPhone(');
    assert.ok(batDau >= 0, 'không thấy function isValidPhone trong JSP');
    const moNgoac = noiDung.indexOf('{', batDau);
    let sau = 0;
    for (let i = moNgoac; i < noiDung.length; i++) {
        if (noiDung[i] === '{') { sau++; }
        if (noiDung[i] === '}') { sau--; }
        if (sau === 0) { return noiDung.slice(batDau, i + 1); }
    }
    assert.fail('function isValidPhone không khép ngoặc');
}

function napHam(tenFile) {
    const nguon = catHam(fs.readFileSync(path.join(ADMIN, tenFile), 'utf8'));
    const sandbox = {};
    vm.createContext(sandbox);
    vm.runInContext(nguon + '\nthis.isValidPhone = isValidPhone;', sandbox);
    return { nguon, isValidPhone: sandbox.isValidPhone };
}

// Server nhận (EmployeeValidatorTest.testPhone_validFormats).
const HOP_LE = [
    '0912345678', '0323456789', '0512345678', '0712345678', '0812345678',
    '+84912345678', '0912 345 678', '0912.345.678', '0912-345-678', '+84 912 345 678',
    // Chỉ toàn khoảng trắng: normalizePhone trả null, ô không bắt buộc nên là hợp lệ.
    '   '
];

// Server từ chối (EmployeeValidatorTest.testPhone_invalidFormats + ca của Task 12.2).
const KHONG_HOP_LE = [
    '0212345678',    // số máy bàn: ca "Xong khi" của Task 12.2
    '02438221234',   // máy bàn 11 số, luật cũ của trình duyệt cho qua
    '0123456789',    // đầu 01 không còn ở VN
    '0612345678',    // đầu 06 không phải di động
    '09123456789',   // 11 số
    '091234567',     // 9 số
    '12345',
    '1912345678',    // không bắt đầu bằng 0 hoặc +84
    '84912345678',   // thiếu dấu +: server không đổi, không khớp
    '+840912345678', // +84 rồi lại 0
    '0912345abc',
    '0912 345 678' // khoảng trắng không ngắt: \s của Java không bỏ, nên server từ chối
];

for (const tenFile of CAC_FORM) {
    test(`${tenFile}: nhận đúng các số server nhận`, () => {
        const { isValidPhone } = napHam(tenFile);
        for (const so of HOP_LE) {
            assert.strictEqual(isValidPhone(so), true, `phải nhận "${so}"`);
        }
    });

    test(`${tenFile}: từ chối đúng các số server từ chối`, () => {
        const { isValidPhone } = napHam(tenFile);
        for (const so of KHONG_HOP_LE) {
            assert.strictEqual(isValidPhone(so), false, `phải từ chối "${so}"`);
        }
    });
}

test('hai form nhân viên dùng cùng một hàm kiểm SĐT', () => {
    assert.strictEqual(napHam('addEmployee.jsp').nguon, napHam('updateEmployee.jsp').nguon);
});

test('catHam lấy trọn thân hàm kể cả ngoặc nhọn trong biểu thức chính quy', () => {
    const jsp = 'var a = 1;\n'
            + 'function isValidPhone(value) {\n'
            + '    if (value) { return /^0[0-9]{8}$/.test(value); }\n'
            + '    return true;\n'
            + '}\n'
            + 'function isValidEmail(value) { return true; }\n';
    const nguon = catHam(jsp);
    assert.ok(nguon.startsWith('function isValidPhone(value) {'));
    assert.ok(nguon.endsWith('return true;\n}'));
    assert.ok(!nguon.includes('isValidEmail'));
});
