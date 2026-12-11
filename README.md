# IVPDS-Infrastructure

Hạ tầng AWS của IVPDS: Terraform, file chạy trên máy chủ, và script vận hành.
Kế hoạch đầy đủ, lý do từng lựa chọn, và các bước theo thứ tự: [PLAN_DEPLOY_AWS.md](PLAN_DEPLOY_AWS.md).

```text
admin.captonse.site ─► CloudFront ─► S3 (admin web)
                           └─ /api/* ─┐
app mobile ─────────────────────────► api.captonse.site ─► EC2: Caddy ─► backend ─► ai
                                                                   │
                                                     RDS PostgreSQL + S3 (audio, model)
```

## Cần có trên máy bạn

- AWS CLI v2, đăng nhập bằng user admin (không phải root): `$env:AWS_PROFILE = "ivpds"`
- Terraform >= 1.11
- Node.js (build admin web)

## Lệnh thường dùng

| Việc | Ở đâu | Lệnh |
|---|---|---|
| Dựng lần đầu | — | Theo PLAN_DEPLOY_AWS.md, mục 4 (GĐ1) và mục 5 (GĐ2) |
| Nhập / đổi bí mật | máy bạn | `.\scripts\set-secrets.ps1` hoặc `.\scripts\set-secrets.ps1 -Only MAIL_PASSWORD` |
| Lần đầu trên máy chủ mới | máy chủ (Session Manager, `sudo -i`) | `/opt/ivpds/IVPDS-Infrastructure/scripts/bootstrap-server.sh` |
| Cập nhật code (sau khi merge vào `main`) | máy chủ | `/opt/ivpds/IVPDS-Infrastructure/scripts/deploy.sh` |
| Áp dụng bí mật mới | máy chủ | `scripts/render-env.sh && scripts/deploy.sh` |
| Đổi model AI | git + máy chủ | sửa `compose/models.env` → merge → `scripts/sync-models.sh && scripts/deploy.sh` (mục 8.3) |
| Trạng thái / log | máy chủ | `docker compose -p ivpds ps` / `docker compose -p ivpds logs -f backend` |
| Cập nhật admin web | máy bạn | `npm run build` → `aws s3 sync dist s3://ivpds-admin-web-cs26 --delete` → invalidation (mục 2.4) |
| Tắt để tiết kiệm | máy bạn | `cd terraform/app; terraform destroy` (RDS tự chụp snapshot cuối) |
| Dựng lại | máy bạn | `terraform apply -var db_restore_snapshot=<tên>` → `bootstrap-server.sh` trên máy chủ |

## Quy tắc

- Tài nguyên do Terraform tạo **chỉ sửa qua file `.tf`**, không sửa trên Console. `terraform plan` phải ra `No changes`.
- Luôn đọc `terraform plan` trước `apply`, nhất là các dòng `destroy` hoặc `replace`.
- Bí mật **chỉ** nằm trong Parameter Store (`/ivpds/prod/*`): không trong git, không trong `terraform.tfvars`,
  không trong Terraform state.
- Model AI không bao giờ nằm trong git; mỗi phiên bản một thư mục trong S3, kèm `MANIFEST.sha256`.

## Xử lý sự cố

| Triệu chứng | Kiểm tra |
|---|---|
| `bootstrap-server.sh`: "first-boot setup has not finished" | Chờ 1–2 phút; xem `/var/log/ivpds-user-data.log` |
| `render-env.sh`: "missing in Parameter Store" | Chạy `set-secrets.ps1` cho các tên được liệt kê |
| `sync-models.sh`: "no MANIFEST.sha256" hoặc "checksum mismatch" | Chạy lại `models-manifest.ps1` rồi `aws s3 sync` thư mục đó |
| `https://api.captonse.site` lỗi chứng chỉ | `nslookup api.captonse.site` phải ra Elastic IP; `docker compose -p ivpds logs caddy` |
| Backend không khởi động, log báo lỗi kết nối DB | RDS đã `Available` chưa; `DB_HOST` trong SSM đúng endpoint chưa |
| Admin web báo 401 dù đăng nhập đúng | PLAN_DEPLOY_AWS.md mục 10, dòng "Authorization" |
| `deploy.sh` hết 15 phút chờ | `docker compose -p ivpds ps` xem service nào chưa `healthy`, rồi xem log của nó |
