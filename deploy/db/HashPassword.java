import java.nio.charset.StandardCharsets;
import org.mindrot.jbcrypt.BCrypt;

/**
 * Băm một mật khẩu bằng jBCrypt, đúng cách ứng dụng băm (AuthService,
 * EmployeeService: BCrypt.hashpw(..., BCrypt.gensalt()), tiền tố $2a$).
 * deploy/db/init-prod.sh dùng để tạo tài khoản admin đầu tiên (Task 11.3).
 *
 * Mật khẩu đọc từ stdin, KHÔNG nhận qua tham số dòng lệnh (lộ trong ps).
 * In ra stdout đúng một dòng là chuỗi băm. Chạy thẳng file nguồn, không biên
 * dịch trước:
 *
 *   printf '%s' "$mat_khau" | java -cp jbcrypt-0.4.jar HashPassword.java
 *
 * File nằm ngoài src/ nên không vào WAR.
 */
public class HashPassword {

    public static void main(String[] args) throws Exception {
        if (args.length > 0) {
            System.err.println("HashPassword: mat khau doc tu stdin, khong nhan tham so.");
            System.exit(2);
        }
        String password = new String(System.in.readAllBytes(), StandardCharsets.UTF_8);
        // Bỏ dấu xuống dòng cuối nếu người gọi dùng echo thay cho printf '%s'.
        while (password.endsWith("\n") || password.endsWith("\r")) {
            password = password.substring(0, password.length() - 1);
        }
        if (password.isEmpty()) {
            System.err.println("HashPassword: stdin khong co mat khau.");
            System.exit(1);
        }
        String hash = BCrypt.hashpw(password, BCrypt.gensalt());
        if (!BCrypt.checkpw(password, hash)) {
            System.err.println("HashPassword: chuoi bam vua tao khong khop mat khau.");
            System.exit(1);
        }
        System.out.println(hash);
    }
}
