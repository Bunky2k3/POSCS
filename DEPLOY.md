# Triển khai và vận hành POSCS

Tài liệu cho người vận hành máy chủ POSCS: dựng lần đầu, cập nhật phiên bản, sao lưu, xử lý sự cố. Chạy thử trên máy cá nhân, không dùng Docker: xem [Phụ lục A](#phụ-lục-a-cài-tay-không-dùng-docker).

POSCS chạy trên **một** máy chủ Linux (VPS) bằng Docker Compose, gồm ba container khai trong `deploy/compose.yaml`:

| Container | Việc | Cổng mở ra ngoài |
|---|---|---|
| `caddy` | Nhận HTTPS, tự cấp và gia hạn chứng chỉ, chuyển yêu cầu cho Tomcat | 80, 443 |
| `tomcat` | Chạy ứng dụng ở đường dẫn `/POSCS` | không |
| `mysql` | CSDL `poscs_db` | không |

Dữ liệu nằm ở thư mục thật trên máy chủ, mặc định `/srv/poscs` (biến `POSCS_DATA_DIR`):

| Thư mục | Nội dung |
|---|---|
| `mysql/` | Dữ liệu MySQL |
| `uploads/` | File tải lên: logo khách hàng, ảnh và catalogue sản phẩm, ảnh đại diện |
| `logs/` | Log Tomcat: `catalina.out`, log theo ngày, access log |
| `caddy/` | Chứng chỉ HTTPS và cấu hình Caddy |

Ba điều không được làm:

- **Không chạy hai bản `tomcat`.** Phiên đăng nhập, bộ đếm đăng nhập sai và bộ gửi thông báo đều nằm trong bộ nhớ.
- **Không mở cổng 8080 hay 3306 ra ngoài.** Mở 8080 thì người ngoài giả được địa chỉ IP để lách khoá đăng nhập.
- **Không đưa `deploy/.env` và các bản sao lưu vào git, chat hay email.** Trong đó có mật khẩu và dữ liệu khách hàng thật.

Quy ước: chỗ ghi `<...>` thì thay bằng giá trị của bạn. Mọi lệnh chạy trong thư mục repo trên VPS (tài liệu này dùng `/opt/poscs`), trừ khi ghi khác.

---

## 1. Chuẩn bị VPS

Cần một VPS đặt tại Việt Nam, Ubuntu LTS, từ 2 vCPU và 4 GB RAM, cùng một tên miền.

### 1.1. Tài khoản và SSH

1. Đăng nhập lần đầu theo cách nhà cung cấp đưa, rồi tạo tài khoản quản trị riêng:
   ```bash
   sudo adduser <tài khoản>
   sudo usermod -aG sudo <tài khoản>
   ```
2. Từ máy của bạn, chép khoá SSH công khai lên cho tài khoản đó (`ssh-copy-id <tài khoản>@<IP VPS>`, hoặc dán khoá vào `~/.ssh/authorized_keys`). Mở một cửa sổ mới, chắc chắn đăng nhập được **bằng khoá**.
3. Tắt đăng nhập bằng mật khẩu và bằng root. **Giữ nguyên cửa sổ đang mở** cho tới khi thử xong, để không tự khoá mình ở ngoài:
   ```bash
   sudo tee /etc/ssh/sshd_config.d/10-poscs.conf >/dev/null <<'EOF'
   PermitRootLogin no
   PasswordAuthentication no
   KbdInteractiveAuthentication no
   EOF
   sudo sshd -t && sudo systemctl reload ssh
   sudo sshd -T | grep -E '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication)'
   ```
   Lệnh cuối phải in `no` ở cả ba dòng. Mở thêm một cửa sổ SSH để thử lại rồi mới đóng cửa sổ cũ.

### 1.2. Tường lửa, cập nhật bảo mật, múi giờ

```bash
sudo ufw allow 22/tcp
sudo ufw allow 80/tcp
sudo ufw allow 443
sudo ufw enable
sudo ufw status

sudo apt update && sudo apt upgrade
sudo apt install -y git curl cron logrotate unattended-upgrades
sudo dpkg-reconfigure -plow unattended-upgrades

sudo timedatectl set-timezone Asia/Ho_Chi_Minh
sudo systemctl restart cron
```

- Cổng container mở bằng `ports:` đi vòng qua `ufw`. Vì vậy thứ giữ cho 8080 và 3306 đóng là `deploy/compose.yaml`, không phải `ufw`: đừng thêm `ports:` cho `tomcat` hay `mysql`.
- Phải đặt múi giờ: lịch sao lưu ở mục 2.6 chạy theo giờ máy chủ. Để giờ UTC thì 02:00 thành 09:00 sáng ở Việt Nam.

### 1.3. Docker

Cài Docker Engine và compose plugin theo trang chính thức: <https://docs.docker.com/engine/install/ubuntu/> (cần Docker 23 trở lên). Sau đó cho tài khoản của bạn dùng Docker, đăng xuất rồi đăng nhập lại SSH:

```bash
sudo usermod -aG docker <tài khoản>
```

Kiểm: `docker compose version` in ra phiên bản mà không cần `sudo`. Ai trong nhóm `docker` cũng có quyền ngang root, nên chỉ thêm người vận hành.

---

## 2. Triển khai lần đầu

### 2.1. Trỏ tên miền

Tạo bản ghi `A` của tên miền trỏ về IP của VPS, chờ tới khi `getent hosts <tên miền>` in đúng IP đó. Caddy chỉ xin được chứng chỉ khi tên miền đã trỏ đúng và cổng 80, 443 mở.

Chỉ tạo bản ghi `A`, chưa tạo `AAAA`: người dùng vào bằng IPv6 có thể bị Docker đổi thành một IP chung, khi đó một người nhập sai mật khẩu 5 lần là nhiều người cùng bị khoá.

### 2.2. Lấy mã nguồn

```bash
sudo install -d -o "$USER" -g "$USER" /opt/poscs
git clone <URL repo> /opt/poscs
cd /opt/poscs
git checkout <tag>
```

`<tag>` là phiên bản cần chạy, ví dụ `v1.0.0`. Git báo "detached HEAD" là đúng: VPS chạy theo tag, không chạy theo nhánh.

### 2.3. Tạo `deploy/.env`

```bash
cp deploy/.env.example deploy/.env
chmod 600 deploy/.env
nano deploy/.env
```

| Biến | Điền gì |
|---|---|
| `MYSQL_ROOT_PASSWORD` | Mật khẩu root của MySQL, chỉ dùng cho việc quản trị |
| `DB_USER` | Để nguyên `poscs_app`. Chỉ gồm chữ, số, gạch dưới; không được là `root` |
| `DB_PASSWORD` | Mật khẩu của tài khoản trên, khác mật khẩu root |
| `MAIL_USERNAME`, `MAIL_PASSWORD` | Gmail gửi thư và mật khẩu ứng dụng 16 ký tự (mục 6.1) |
| `MAIL_FROM` | Để trống |
| `POSCS_DOMAIN` | Tên miền, không có `https://`, không có `/` ở cuối |
| `POSCS_DATA_DIR` | Thư mục dữ liệu, mặc định `/srv/poscs` |

- Sinh mỗi mật khẩu CSDL bằng một lần chạy `openssl rand -hex 24`. Chỉ dùng chữ và số: ký tự `$ " ' \` và dấu cách làm hỏng việc đọc file.
- `DB_USER` và `DB_PASSWORD` chỉ được dùng để tạo tài khoản ở lần MySQL khởi tạo đầu tiên. Điền đúng ngay từ đầu; đổi về sau phải theo mục 5.5.
- Giữ một bản các giá trị này trong trình quản lý mật khẩu. Bản sao lưu ở mục 5.3 **không** gồm `deploy/.env`.

### 2.4. Khởi tạo CSDL và chạy

1. Bật MySQL, chờ sẵn sàng:
   ```bash
   docker compose -f deploy/compose.yaml up -d --wait --wait-timeout 240 mysql
   ```
2. Khởi tạo `poscs_db`. Lệnh này build image ứng dụng lần đầu nên mất vài phút:
   ```bash
   deploy/db/init-prod.sh --admin-email <email cá nhân của admin>
   ```
   - Email phải là hộp thư thật mà admin đọc được: mã OTP khi quên mật khẩu gửi về đây.
   - CSDL tạo ra có đủ cấu trúc, dữ liệu danh mục (vai trò, phòng ban, tỉnh và xã, sản phẩm POSTEF, quy tắc đánh giá khách hàng) và một tài khoản `admin`. Không có khách hàng, hợp đồng hay tài khoản mẫu.
   - **Chép ngay dòng `Mat khau tam:`**, nó chỉ hiện một lần.
   - Script từ chối chạy khi `poscs_db` đã có bảng, nên chạy nhầm lần hai không mất dữ liệu.
3. Bật cả bộ:
   ```bash
   docker compose -f deploy/compose.yaml up -d
   docker compose -f deploy/compose.yaml ps
   ```
   `ps` phải có đủ ba container đang chạy, và chỉ `caddy` mở cổng `80`, `443` ra ngoài.
4. Kiểm nhanh, kèm đăng nhập bằng mật khẩu tạm:
   ```bash
   read -rsp 'Mat khau tam: ' SMOKE_PASSWORD; echo; export SMOKE_PASSWORD
   SMOKE_USER=admin SMOKE_EXPECT_PASSWORD_CHANGE=1 deploy/smoke.sh https://<tên miền>
   unset SMOKE_PASSWORD
   ```
   Dòng cuối phải là `Smoke test: qua het.`

Không dùng `db/schema.sql` để dựng CSDL thật: file đó chứa dữ liệu mẫu và tài khoản mẫu có mật khẩu công khai.

### 2.5. Thiết lập trong ứng dụng

1. Mở `https://<tên miền>/`, đăng nhập `admin` bằng mật khẩu tạm. Hệ thống bắt đổi mật khẩu, đăng nhập lại, rồi bổ sung thông tin cá nhân.
2. Vào **Thông tin chi nhánh** ở thanh bên trái, khai Giám đốc chi nhánh, bấm **Lưu thay đổi**. Đây là người ký bên mình trên mọi hợp đồng.
3. Gửi thử một mã OTP theo mục 6.3. Làm ngay hôm nay: có nhà cung cấp chặn cổng gửi thư 587 với tài khoản mới và phải gửi yêu cầu mới mở.
4. Tạo tài khoản cho nhân viên ở trang **Nhân viên**, rồi vào trang chi tiết từng người bấm **Gửi thông tin tài khoản**.

### 2.6. Sao lưu tự động và xoay log

```bash
sudo install -m 644 -o root -g root deploy/cron/poscs /etc/cron.d/poscs
sudo nano /etc/cron.d/poscs
sudo install -m 644 -o root -g root deploy/logrotate/poscs /etc/logrotate.d/poscs
sudo logrotate -d /etc/logrotate.d/poscs
```

- Trong `/etc/cron.d/poscs`: `POSCS_REPO` là thư mục repo (`/opt/poscs`), `POSCS_DATA_DIR` phải trùng `deploy/.env`.
- Đổi `POSCS_DATA_DIR` khác `/srv/poscs` thì sửa cả đường dẫn trong `/etc/logrotate.d/poscs`.
- `logrotate -d` chỉ chạy thử, không đổi gì; không được báo `error`.

Lịch chạy: 02:00 sao lưu; 03:00 xoá log theo ngày cũ hơn 30 ngày; `catalina.out` xoay mỗi ngày, giữ 14 bản.

Cuối cùng, sao lưu tay một lần rồi **khôi phục thử** theo mục 5.4. Sáng hôm sau kiểm cron đã chạy:

```bash
sudo journalctl -t poscs-backup --since yesterday
```

---

## 3. Cập nhật phiên bản

### 3.1. Các bước

Làm ngoài giờ hành chính và báo chi nhánh trước: ai đang đăng nhập sẽ bị đăng xuất, ứng dụng ngắt khoảng nửa phút.

Thứ tự luôn là **sao lưu trước, CSDL trước, code sau**. Code mới chạy trên CSDL cũ thì thao tác lưu hỏng.

1. Ghi lại tag đang chạy (để quay lui), rồi lấy phiên bản mới. Lệnh này chưa đổi ứng dụng đang chạy:
   ```bash
   cd /opt/poscs
   git describe --tags
   git fetch --tags
   git checkout <tag mới>
   ```
2. Sao lưu. Chép lại hai đường dẫn file script in ra:
   ```bash
   sudo deploy/backup.sh
   ```
3. Xem file migration sẽ áp, thấy hợp lý thì áp:
   ```bash
   deploy/db/migrate.sh --status
   deploy/db/migrate.sh
   ```
   File chỉ chứa dữ liệu mẫu tự bị bỏ qua. `migrate.sh` báo lỗi thì **dừng, không làm bước 4**: ứng dụng cũ vẫn đang chạy, xem mục 7.
4. Dựng lại ứng dụng:
   ```bash
   docker compose -f deploy/compose.yaml up -d --build
   ```
5. Kiểm nhanh:
   ```bash
   deploy/smoke.sh https://<tên miền>
   ```
   Muốn kiểm cả đăng nhập thì đặt `SMOKE_USER` và `SMOKE_PASSWORD` như bước 4 của mục 2.4, bỏ `SMOKE_EXPECT_PASSWORD_CHANGE=1`.

Có file không tự cập nhật theo các bước trên. Xem bản mới có đổi chúng không:

```bash
git diff --name-only <tag cũ> <tag mới> -- deploy/
```

| File đổi | Làm thêm |
|---|---|
| `deploy/Caddyfile` | `docker compose -f deploy/compose.yaml restart caddy` |
| `deploy/cron/poscs`, `deploy/logrotate/poscs` | Cài lại như mục 2.6, nhớ sửa lại `POSCS_REPO` và `POSCS_DATA_DIR` |
| `deploy/.env.example` | Có biến mới thì thêm vào `deploy/.env` **trước** bước 2 |

Mỗi lần build để lại image cũ. Đĩa đầy dần (`df -h`) thì dọn bằng `docker image prune`.

### 3.2. Quay lui khi bản mới lỗi

1. Trở về tag trước và dựng lại. **Không đụng CSDL**: cột hay bảng thừa không làm hỏng code cũ.
   ```bash
   git checkout <tag trước>
   docker compose -f deploy/compose.yaml up -d --build
   deploy/smoke.sh https://<tên miền>
   ```
2. **Chỉ khi migration làm hỏng dữ liệu** mới khôi phục bản sao chụp ở bước 2 của mục 3.1, sau khi đã làm xong bước trên. Mọi thứ nhập sau lúc chụp sẽ mất, nên báo chi nhánh trước. Lệnh ở mục 5.4, phần "Ghi đè dữ liệu thật".

---

## 4. Phát hành phiên bản

Merge vào `main` **không** tự đưa lên VPS. Chỉ triển khai khi người phụ trách dự án đặt tag `vX.Y.Z`. Quy trình đầy đủ nằm ở mục "Hướng dẫn: cập nhật code sau khi đã lên VPS" cuối [task_tracker_deploy.md](task_tracker_deploy.md); tóm tắt:

**Bản thường**

1. Các thay đổi đã merge vào `main`, CI xanh, đã chạy thử thật trên máy dev. Có đổi giao diện thì hướng dẫn sử dụng đã theo kịp.
2. Đặt tag trên `main`: có tính năng thì tăng số giữa (`v1.1.0`), chỉ sửa lỗi thì tăng số cuối (`v1.1.1`).
   ```bash
   git tag -a v1.1.0 -m "Mô tả ngắn"
   git push origin v1.1.0
   ```
3. Báo chi nhánh giờ cập nhật, rồi triển khai theo mục 3.1.

**Sửa gấp khi `main` đang có việc dở**

1. Lần đầu của dòng phiên bản, tạo nhánh từ tag đang chạy:
   ```bash
   git switch -c release/v1.1 v1.1.0
   git push -u origin release/v1.1
   ```
2. Sửa trên một nhánh tách từ `release/v1.1`, mở PR vào `release/v1.1`, CI xanh thì merge.
3. Đặt tag `v1.1.1` trên `release/v1.1`, triển khai theo mục 3.1.
4. Đưa bản sửa về `main` bằng PR hoặc cherry-pick, để bản sau không mất nó.

**Luật cho migration** (chi tiết ở [db/migrations/README.md](db/migrations/README.md))

- Trong một bản phát hành, migration chỉ **thêm** cột hoặc bảng. Xoá hay đổi tên phải tách làm hai bản. Nhờ vậy quay lui không phải đụng CSDL.
- File chỉ gieo dữ liệu mẫu phải có dòng đầu `-- poscs:demo-only`.
- Bảng danh mục mới mà máy chủ thật cần dữ liệu: gieo trong migration thường và trong `db/schema.sql`, rồi thêm tên bảng vào `deploy/db/reference-tables.txt`.

---

## 5. Vận hành hằng ngày

### 5.1. Trạng thái, dừng, chạy lại

```bash
docker compose -f deploy/compose.yaml ps
docker compose -f deploy/compose.yaml restart tomcat
docker compose -f deploy/compose.yaml stop
docker compose -f deploy/compose.yaml up -d
```

Các container tự chạy lại khi lỗi hoặc khi VPS khởi động lại, trừ container bạn đã tự `stop`. Khởi động lại `tomcat` làm mọi người bị đăng xuất.

### 5.2. Xem log

| Log | Xem ở đâu |
|---|---|
| Ứng dụng | `docker compose -f deploy/compose.yaml logs --tail 200 tomcat`, hoặc file `/srv/poscs/logs/catalina.out` |
| Ứng dụng, xem trên web | Admin mở `https://<tên miền>/POSCS/systemLog` (trang **Nhật ký hệ thống**, không có trong menu) |
| Ai truy cập, từ IP nào | `/srv/poscs/logs/localhost_access_log.<ngày>.txt` |
| HTTPS, chứng chỉ | `docker compose -f deploy/compose.yaml logs caddy` |
| CSDL | `docker compose -f deploy/compose.yaml logs mysql` |
| Sao lưu, dọn log | `sudo journalctl -t poscs-backup`, `sudo journalctl -t poscs-logs` |

### 5.3. Sao lưu

```bash
sudo deploy/backup.sh
sudo ls -lh /var/backups/poscs
```

Mỗi lần chạy tạo hai file cùng mốc giờ Việt Nam trong `/var/backups/poscs`:

- `poscs_db_<ngày>-<giờ>.sql.gz`: CSDL
- `uploads_<ngày>-<giờ>.tar.gz`: thư mục file tải lên

Script giữ 14 bản mới nhất mỗi loại, và chỉ xoá bản cũ khi bản mới đã ghi xong và đọc lại được. Người dùng vẫn làm việc được trong lúc sao lưu. Đổi nơi để bằng `sudo BACKUP_DIR=<thư mục> deploy/backup.sh`.

**Bản sao nằm cùng VPS: mất VPS là mất luôn bản sao.** Hiện chưa có bước tự gửi ra nơi khác.

### 5.4. Khôi phục

**Khôi phục thử** không đụng dữ liệu thật. Nên làm sau lần cài đầu và định kỳ, vì bản sao chưa từng khôi phục thử thì chưa chắc dùng được:

```bash
sudo deploy/restore.sh /var/backups/poscs/<file poscs_db_....sql.gz> --uploads /var/backups/poscs/<file uploads_....tar.gz>
```

Script nạp vào CSDL riêng `poscs_restore_check` và in số dòng từng bảng cạnh `poscs_db`. File tải lên được bung ra `/var/backups/poscs/restore-check/uploads`. Xem xong thì xoá CSDL thử:

```bash
docker compose -f deploy/compose.yaml exec mysql \
  sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "DROP DATABASE poscs_restore_check"'
```

**Ghi đè dữ liệu thật** chỉ dùng khi dữ liệu đã hỏng. Mọi thứ nhập sau lúc chụp bản sao sẽ mất:

```bash
sudo deploy/restore.sh /var/backups/poscs/<file poscs_db_....sql.gz> --into poscs_db --yes
deploy/smoke.sh https://<tên miền>
```

- Muốn khôi phục cả file tải lên thì thêm `--uploads <file uploads_....tar.gz>`. Thư mục cũ được giữ ở `/srv/poscs/uploads.before-restore-<giờ>`, kiểm xong tự xoá.
- Script tự dừng `tomcat`, chụp hiện trạng bằng `backup.sh`, nạp bản sao, rồi bật lại `tomcat`.
- Script báo `tomcat de DUNG` nghĩa là bản sao cũ hơn code đang checkout. Chạy `deploy/db/migrate.sh` (hoặc checkout đúng tag của bản sao rồi dựng lại), sau đó `docker compose -f deploy/compose.yaml start tomcat`.
- Khôi phục lỗi giữa chừng thì `tomcat` vẫn dừng; script in sẵn lệnh để quay về hiện trạng cũ.

### 5.5. Đổi cấu hình trong `deploy/.env`

Sửa file xong, chạy lệnh dưới. Docker chỉ tạo lại container có biến đổi:

```bash
docker compose -f deploy/compose.yaml up -d
```

Riêng `DB_PASSWORD` phải đổi trong MySQL trước:

1. Mở MySQL bằng root:
   ```bash
   docker compose -f deploy/compose.yaml exec mysql sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD"'
   ```
2. Gõ lệnh sau (thay `poscs_app` nếu `DB_USER` khác), rồi `exit`:
   ```sql
   ALTER USER 'poscs_app'@'%' IDENTIFIED BY '<mật khẩu mới>';
   ```
3. Sửa `DB_PASSWORD` trong `deploy/.env` cho khớp, rồi chạy lệnh `up -d` ở trên.

---

## 6. Email (Gmail SMTP)

POSCS gửi hai loại thư: **mã OTP** khi quên mật khẩu và **thông tin tài khoản** cho nhân viên. Cả hai đi qua một tài khoản Gmail chung, đọc từ biến môi trường, nên đổi người gửi không phải sửa code.

| Biến | Ý nghĩa |
|---|---|
| `MAIL_USERNAME` | Địa chỉ Gmail dùng để gửi |
| `MAIL_PASSWORD` | **Mật khẩu ứng dụng** 16 ký tự của địa chỉ trên, không phải mật khẩu đăng nhập Gmail |
| `MAIL_FROM` | Người gửi hiển thị. Để trống thì dùng `MAIL_USERNAME` |
| `MAIL_SMTP_HOST`, `MAIL_SMTP_PORT` | Mặc định `smtp.gmail.com`, `587`. `deploy/compose.yaml` không truyền hai biến này vào container: dùng dịch vụ khác Gmail thì phải khai thêm ở đó |

Thiếu `MAIL_USERNAME` hoặc `MAIL_PASSWORD` thì ứng dụng không gửi thư mà ghi mã OTP và mật khẩu tạm ra log. Vì vậy `compose.yaml` bắt buộc có cả hai.

### 6.1. Lấy mật khẩu ứng dụng

1. Đăng nhập tài khoản Gmail dùng để gửi, vào <https://myaccount.google.com/security> và bật **Xác minh 2 bước** nếu chưa bật.
2. Mở <https://myaccount.google.com/apppasswords>, đặt tên dễ nhận ra (ví dụ `POSCS VPS`), bấm **Tạo**.
3. Google hiện mã 16 chữ cái **một lần**. Chép lại và **bỏ hết dấu cách**. Giữ mã như mật khẩu.

Mỗi máy dùng một mã riêng (VPS một mã, máy dev một mã), để thu hồi mã này không làm hỏng máy kia.

Không mở được trang mật khẩu ứng dụng thường do: chưa bật Xác minh 2 bước; Xác minh 2 bước chỉ dùng khoá bảo mật hoặc tài khoản bật Chương trình Bảo vệ nâng cao; hoặc tài khoản Google Workspace bị quản trị viên tắt tính năng này (khi đó dùng một Gmail cá nhân).

### 6.2. Đổi người gửi trên VPS

1. Sửa `MAIL_USERNAME`, `MAIL_PASSWORD` trong `deploy/.env`. Để trống `MAIL_FROM`: Gmail chỉ cho gửi dưới tên chính tài khoản đó hoặc bí danh đã xác minh.
2. Tạo lại container `tomcat` (người đang đăng nhập bị đăng xuất):
   ```bash
   docker compose -f deploy/compose.yaml up -d tomcat
   ```
   Không dùng `restart`: lệnh đó giữ nguyên biến cũ.
3. Kiểm theo mục 6.3.
4. Không dùng Gmail cũ nữa thì vào trang mật khẩu ứng dụng của nó, xoá mã đã cấp.

Đổi mật khẩu đăng nhập của Gmail thì Google **thu hồi mọi mật khẩu ứng dụng** của tài khoản đó, và POSCS ngừng gửi thư. Khi đó lấy mã mới rồi làm lại các bước trên.

### 6.3. Kiểm tra gửi thư

1. Ở trang đăng nhập bấm **Quên mật khẩu?**, nhập tên đăng nhập của một tài khoản có email cá nhân là hộp thư bạn đọc được, bấm **Gửi mã OTP**.
2. Xem hộp thư đó, cả mục Spam. Thư phải tới, và người gửi đúng là Gmail đã khai.
3. Bỏ trang nhập OTP. Mã hết hạn sau 5 phút, mật khẩu tài khoản giữ nguyên.

Đừng thử bằng nút **Gửi thông tin tài khoản** ở trang chi tiết nhân viên: nút đó cấp mật khẩu mới cho nhân viên.

Trang Quên mật khẩu **không báo lỗi gửi thư**, vì thư được gửi ngầm. Không thấy thư thì tìm trong log:

```bash
docker compose -f deploy/compose.yaml logs tomcat | grep -A 5 'Loi gui email'
```

| Log | Nguyên nhân | Cách sửa |
|---|---|---|
| `Loi gui email otp` kèm `535` hoặc `Username and Password not accepted` | Mật khẩu ứng dụng sai, còn dấu cách, hoặc đã bị thu hồi | Tạo mã mới, làm lại mục 6.2 |
| `Loi gui email otp` kèm lỗi kết nối hoặc hết thời gian chờ | Cổng 587 bị chặn | Thử lệnh dưới bảng; bị chặn thì yêu cầu nhà cung cấp VPS mở |
| `[DEV MODE] Chua cau hinh SMTP` | Ứng dụng không nhận được biến (thường gặp trên máy dev) | Đặt đủ hai biến, khởi động lại Tomcat |
| Không có dòng lỗi | Tài khoản không có email cá nhân, gõ sai tên đăng nhập, hoặc thư nằm trong Spam | Kiểm lại ba điều đó |

Thử cổng 587 từ VPS; in `mo` là thông:

```bash
timeout 10 bash -c '</dev/tcp/smtp.gmail.com/587' && echo mo || echo 'bi chan'
```

Gmail giới hạn khoảng 500 thư mỗi ngày cho một tài khoản, đủ cho OTP và thư tài khoản của chi nhánh.

### 6.4. Đổi người gửi trên máy dev (Windows)

1. Bấm Start, gõ `environment`, mở **Edit the system environment variables** → **Environment Variables...**
2. Ở khung **System variables**, đặt `MAIL_USERNAME` và `MAIL_PASSWORD`. Không tạo cùng tên ở khung User variables, vì biến User đè biến System.
3. **Khởi động lại máy**, rồi mở NetBeans và chạy POSCS. Tomcat, NetBeans hay trình mở nhanh (như Flow Launcher) đang chạy vẫn giữ giá trị cũ.
4. Kiểm theo mục 6.3; log nằm ở cửa sổ Output của NetBeans.

---

## 7. Sự cố thường gặp

| Hiện tượng | Nguyên nhân thường gặp | Cách xử lý |
|---|---|---|
| **Mọi** tài khoản đều báo "Sai tên đăng nhập hoặc mật khẩu." | Ứng dụng không vào được CSDL: sai `DB_PASSWORD`, hoặc `mysql` không chạy. Màn hình chỉ báo sai mật khẩu, lỗi thật nằm trong log | Tìm `Loi truy van dang nhap` trong log `tomcat`. Có `Access denied` thì làm khớp `DB_PASSWORD` theo mục 5.5; lỗi kết nối thì xem `ps` và log `mysql` |
| Cả chi nhánh cùng bị báo "Bạn đã nhập sai quá nhiều lần. Vui lòng thử lại sau ít phút." | Khoá theo IP: 5 lần sai liên tiếp thì khoá 15 phút | Xem mục 7.1 |
| Mã OTP không tới | Sai mật khẩu ứng dụng hoặc cổng 587 bị chặn | Mục 6.3 |
| Giờ, ngày hiển thị lệch | Sai múi giờ trong container | Xem mục 7.2 |
| Trình duyệt báo lỗi chứng chỉ, hoặc không vào được trang | Tên miền chưa trỏ đúng, `POSCS_DOMAIN` sai, hoặc cổng 80, 443 bị chặn | Xem log `caddy`; kiểm `getent hosts <tên miền>` và `sudo ufw status` |
| Lệnh `docker compose` báo `Thieu ... trong deploy/.env` | Thiếu biến bắt buộc | Điền biến đó vào `deploy/.env` |
| `migrate.sh` báo `LOI khi ap ...` | File migration lỗi giữa chừng. Phần cấu trúc đã đổi **không** được hoàn tác | Không dựng code mới. Gửi nguyên thông báo lỗi cho người phát triển; chữa xong thì chạy lại `migrate.sh`. Không chữa được thì quay lui theo mục 3.2 |
| `backup.sh` báo `phai chay bang root` | Thiếu `sudo` | Chạy lại với `sudo` |

### 7.1. Cả chi nhánh cùng bị khoá đăng nhập

Xem cột đầu tiên (IP) của access log hôm nay:

```bash
sudo tail -n 20 /srv/poscs/logs/localhost_access_log.$(date +%F).txt
```

- **IP công cộng của chi nhánh:** hệ thống chạy đúng. Các máy trong văn phòng thường ra mạng bằng chung một IP, nên một người nhập sai 5 lần là cả văn phòng bị khoá. Chờ 15 phút. Cần gấp thì khởi động lại `tomcat` để xoá bộ đếm (mọi người bị đăng xuất).
- **Mọi dòng cùng một IP nội bộ, dạng `172.x.x.x`:** Tomcat không nhận được IP thật. Kiểm `RemoteIpValve` còn trong `deploy/tomcat/server.xml`, tên miền không có bản ghi `AAAA` (mục 2.1), rồi dựng lại bằng `docker compose -f deploy/compose.yaml up -d --build`.

### 7.2. Giờ bị lệch

Cả hai lệnh phải in đúng giờ Việt Nam; lệnh đầu kèm `+0700`:

```bash
docker compose -f deploy/compose.yaml exec tomcat date '+%F %T %z'
docker compose -f deploy/compose.yaml exec mysql sh -c 'mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "SELECT NOW()"'
```

Lệch múi giờ thì kiểm `TZ` trong `Dockerfile`, `TZ` và `--default-time-zone` trong `deploy/compose.yaml`. Đúng múi giờ mà sai vài phút thì đồng hồ VPS lệch: xem `timedatectl`.

---

## Phụ lục A. Cài tay, không dùng Docker

Dùng cho máy dev hoặc máy thử. Máy chủ thật dùng Docker Compose như trên: `init-prod.sh`, `migrate.sh`, `backup.sh` và `restore.sh` chỉ chạy được với bộ Docker.

**Cần có:** JDK 21, Apache Tomcat 11, MySQL 8 trở lên, Apache Ant (NetBeans có sẵn).

**1. Build WAR.** Chạy ở gốc repo, ra `dist/POSCS.war`:

```bash
ant -Dj2ee.platform.classpath=lib-build/jakarta.servlet-api-6.1.jar \
    -Dlibs.CopyLibs.classpath=lib-build/org-netbeans-modules-java-j2seproject-copylibstask.jar \
    dist
```

Hai tham số `-D` thay cho phần NetBeans thường tự cấp; thiếu thì Ant dừng và báo "The Java EE server classpath is not correctly set up". Trong NetBeans, chọn Clean and Build là đủ.

**2. Dựng CSDL.** `db/schema.sql` **xoá và tạo lại mọi bảng**, kèm dữ liệu mẫu:

```bash
mysql -u root -p -e "CREATE DATABASE poscs_db CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
mysql --default-character-set=utf8mb4 -u root -p poscs_db < db/schema.sql
```

Trên Windows chạy bằng Git Bash, vì PowerShell không hỗ trợ dấu `<`. `schema.sql` đã gồm mọi thay đổi tới hiện tại. CSDL có sẵn dữ liệu thì áp từng file mới theo [db/migrations/README.md](db/migrations/README.md).

**3. Đặt biến môi trường** cho tiến trình Tomcat (`bin/setenv.sh`, `bin/setenv.bat`, hoặc biến hệ thống):

| Biến | Khi không đặt |
|---|---|
| `DB_URL` | `jdbc:mysql://localhost:3306/poscs_db` |
| `DB_USER` | `root` |
| `DB_PASSWORD` | Rỗng. Không có mật khẩu mặc định, phải tự đặt |
| `MAIL_USERNAME`, `MAIL_PASSWORD` | Không gửi thư; mã OTP và mật khẩu tạm in ra log |
| `UPLOAD_DIR` | Thư mục `poscs_uploads` trong thư mục cá nhân của người chạy Tomcat |
| `LOG_DIR` | Thư mục `logs/` của Tomcat |

**4. Chạy.** Chép `dist/POSCS.war` vào `webapps/` của Tomcat, mở `http://localhost:8080/POSCS/`.

**Nếu buộc phải cho người ngoài truy cập bản cài tay:**

- Dùng tài khoản MySQL riêng chỉ có quyền `SELECT, INSERT, UPDATE, DELETE` trên `poscs_db`, không dùng `root`.
- Xoá hoặc đổi mật khẩu mọi tài khoản mẫu của `schema.sql`.
- Đặt một máy chủ HTTPS đứng trước Tomcat, không mở cổng 8080 và 3306 ra ngoài.
- Thêm `RemoteIpValve` vào `conf/server.xml` như trong `deploy/tomcat/server.xml`. Nhờ nó, khoá đăng nhập tính đúng IP người dùng và cookie phiên tự có cờ `Secure`, không cần bật `<secure>` trong `web/WEB-INF/web.xml`.
- Đặt múi giờ `Asia/Ho_Chi_Minh` cho Tomcat (`-Duser.timezone=Asia/Ho_Chi_Minh`) và MySQL (`default-time-zone=+07:00`).
