# Image chạy POSCS: Tomcat 11 (JDK 21) + WAR dựng bằng Ant (Task 11.1).
# Dùng qua deploy/compose.yaml, không chạy riêng. Build cần BuildKit (mặc định
# từ Docker 23) vì có COPY --chmod và heredoc.
#
# Mọi image ghim tag cụ thể (tra Docker Hub ngày 05/12/2026). Nâng phiên bản thì
# sửa tag ở đây, build lại rồi chạy deploy/smoke.sh. Riêng Tomcat:
# deploy/tomcat/server.xml là bản chép conf/server.xml của ĐÚNG tag bên dưới,
# đổi tag thì chép lại file đó từ tag mới và thêm lại các chỗ ghi "POSCS (Task 11.1)".

# ---------- Tầng build: dựng dist/POSCS.war ----------
FROM eclipse-temurin:21.0.13.1_2-jdk-noble AS build

# Ant lấy từ apt của Ubuntu; lệnh ant vẫn chạy bằng JDK Temurin của image vì
# JAVA_HOME đã đặt sẵn. Tầng này bỏ đi sau khi build, không vào image chạy.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ant \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /src
COPY . .

# Cùng lệnh với bước test trong .github/workflows/tests.yml, chỉ đổi target
# thành dist và không chạy test. Hai -D thay cho classpath của Tomcat và
# CopyLibs mà NetBeans thường tự cấp; cả hai jar nằm sẵn trong lib-build/ và
# không vào WAR.
RUN ant -Dj2ee.platform.classpath=/src/lib-build/jakarta.servlet-api-6.1.jar \
        -Dlibs.CopyLibs.classpath=/src/lib-build/org-netbeans-modules-java-j2seproject-copylibstask.jar \
        dist

# ---------- Tầng chạy ----------
# Bản jdk, không phải jre: Task 11.3 chạy file nguồn Java (băm mật khẩu admin)
# bằng lệnh java trong chính container này.
FROM tomcat:11.0.29-jdk21-temurin-noble

# Múi giờ Việt Nam cho cả hệ điều hành trong container (lệnh date, giờ trong
# log) lẫn JVM (giờ ứng dụng tính hạn, ghi vào CSDL). file.encoding cố định
# UTF-8 cho log và file tiếng Việt, không phụ thuộc locale của image.
ENV TZ=Asia/Ho_Chi_Minh \
    CATALINA_OPTS="${CATALINA_OPTS:+$CATALINA_OPTS }-Duser.timezone=Asia/Ho_Chi_Minh -Dfile.encoding=UTF-8"

COPY deploy/tomcat/server.xml $CATALINA_HOME/conf/server.xml

# Tên file quyết định đường dẫn: POSCS.war chạy ở /POSCS, giống lúc cài tay.
COPY --from=build /src/dist/POSCS.war $CATALINA_HOME/webapps/POSCS.war

# Chạy Tomcat ở tiền cảnh. Log của ứng dụng (slf4j-simple) ra stderr, còn
# trang Nhật ký hệ thống chỉ đọc file trong ${catalina.base}/logs (NFR-17),
# nên stdout và stderr của Tomcat được ghi đồng thời vào logs/catalina.out và
# ra docker logs.
#
# Script này là PID 1: nhận SIGTERM của docker stop, chuyển cho java để Tomcat
# dừng service êm, rồi chờ java thoát VÀ tee ghi xong những dòng log cuối mới
# thoát. Không dùng "exec catalina.sh run | tee": khi PID 1 (java) thoát thì
# tiến trình tee bị kill ngay, mất đúng mấy dòng báo dừng service.
COPY --chmod=755 <<'EOF' /usr/local/bin/poscs-run.sh
#!/bin/bash
set -u

log_dir="${CATALINA_BASE:-$CATALINA_HOME}/logs"
mkdir -p "$log_dir"

# Container khởi động lại (restart) vẫn giữ /tmp cũ, nên xoá pipe cũ trước.
pipe=/tmp/poscs-catalina.pipe
rm -f "$pipe"
mkfifo "$pipe"

tee -a "$log_dir/catalina.out" < "$pipe" &
tee_pid=$!

# catalina.sh run tự exec sang java, nên $! chính là PID của java.
catalina.sh run > "$pipe" 2>&1 &
java_pid=$!

trap 'kill -TERM "$java_pid" 2>/dev/null' TERM INT

# wait trả về sớm (mã > 128) khi có tín hiệu; chờ lại tới khi java thật sự thoát.
while :; do
    wait "$java_pid"
    status=$?
    kill -0 "$java_pid" 2>/dev/null || break
done

# java thoát thì tee đọc hết pipe rồi tự dừng.
wait "$tee_pid"
exit "$status"
EOF

EXPOSE 8080
CMD ["/usr/local/bin/poscs-run.sh"]
