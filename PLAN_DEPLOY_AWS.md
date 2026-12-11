# PLAN_DEPLOY_AWS — Đưa IVPDS lên AWS

Trạng thái: **ĐÃ DUYỆT — C1–C3 ĐÃ VIẾT, CHỜ REVIEW + MERGE**. Chưa có gì được tạo trên AWS.
Ngày: 2026-12-12. Bản 3: dùng Terraform; cập nhật theo code thật của C1–C3.

---

## 0. Quyết định đã chốt

| # | Quyết định | Giá trị |
|---|---|---|
| Q1 | Cách deploy | Riêng từng phần: GĐ1 backend + AI → GĐ2 admin web → GĐ3 app mobile |
| Q2 | Database / audio | **B2**: Amazon RDS PostgreSQL + Amazon S3 (đúng mục 15 README: PostgreSQL → RDS, MinIO → S3) |
| Q3 | Truy cập | Closed beta. Admin web **chỉ cần đăng nhập** (không chặn IP). Người dùng tự đăng ký trên app nhưng tài khoản **chờ admin duyệt** |
| Q4 | Tên miền | `captonse.site`, DNS giữ ở Nhân Hòa (`ns*.zonedns.vn`), thêm bản ghi bằng tay |
| Q5 | HTTPS | `api.` dùng Caddy + Let's Encrypt; `admin.` dùng chứng chỉ AWS (ACM) trên CloudFront |
| Q6 | Model AI | Code lấy từ GitHub; model lấy từ **S3 bucket riêng tư**, không bao giờ đưa lên GitHub |
| Q7 | Region | `ap-southeast-1` (Singapore), gần Việt Nam nhất |
| Q8 | Hạ tầng | **Terraform** tạo mọi tài nguyên AWS. Làm tay: DNS ở Nhân Hòa, giá trị bí mật, bảo mật tài khoản AWS |

Việc làm ở mỗi bước được ghi rõ:
**[Bạn – AWS]** bấm trên AWS Console, **[Bạn – Terraform]** chạy lệnh Terraform trên máy bạn,
**[Bạn – Nhân Hòa]** thêm bản ghi DNS, **[Bạn – máy chủ]** chạy lệnh trên EC2, **[Claude]** viết code hoặc file cấu hình.

---

## 1. Kiến trúc đích

```text
                         Internet
            ┌───────────────┴────────────────┐
            │                                │
  admin.captonse.site                 api.captonse.site
            │                                │  (A record → Elastic IP)
       CloudFront ──── /api/* ──────────────►│
            │                                ▼
   S3 (admin web, riêng tư)        ┌──────── EC2 (Ubuntu 24.04) ────────┐
                                   │  Caddy :80/:443 (HTTPS tự động)    │
   App mobile ── HTTPS ───────────►│     │                              │
                                   │     ▼                              │
                                   │  backend :8080 ──► ai :8000        │
                                   │  (Spring Boot)     (FastAPI,       │
                                   │     │               Whisper, NLP)  │
                                   └─────┼───────────────────▲──────────┘
                                         │                   │ model (đọc lúc deploy)
                         ┌───────────────┼──────────┐        │
                         ▼               ▼          │   S3 ivpds-models (riêng tư)
               RDS PostgreSQL 17    S3 ivpds-audio  │
               (không public)       (riêng tư)      │
```

- Chỉ Caddy mở ra Internet (cổng 80/443). Backend, AI và RDS không có cổng public.
- Không mở cổng SSH 22: vào máy chủ bằng **SSM Session Manager** ngay trong AWS Console.
- Admin web gọi `/api/v1` cùng origin; CloudFront chuyển `/api/*` về `api.captonse.site`, nên **không phải bật CORS**.
- MinIO và Mailpit chỉ dùng khi dev, không có trên AWS. Mail dùng SMTP thật (Gmail app password).

### 1.1 Terraform chia làm 3 phần (stack)

Mục đích: **tắt phần tốn tiền mà vẫn giữ dữ liệu và IP**.

| Stack | Gồm | Khi nào destroy |
|---|---|---|
| `terraform/bootstrap` | S3 bucket lưu Terraform state (bật versioning) | Chỉ khi gỡ bỏ toàn bộ dự án |
| `terraform/base` (lâu dài, gần như miễn phí) | S3 audio / models / admin web, IAM role + user + policy, security group, **Elastic IP**, chỗ chứa tham số SSM, budget, ACM + CloudFront (GĐ2) | Chỉ khi gỡ bỏ toàn bộ |
| `terraform/app` (tốn tiền) | RDS, EC2, gắn Elastic IP vào EC2 | **Khi không dùng**, để tiết kiệm. RDS tự chụp snapshot cuối trước khi xóa |

Elastic IP nằm ở `base`, nên tắt rồi dựng lại `app` thì **IP không đổi, không phải sửa DNS**.

Quy tắc: **không sửa trên Console** các tài nguyên do Terraform quản lý. Muốn đổi thì sửa file `.tf`,
nếu không lần `apply` sau sẽ ghi đè hoặc báo lệch (drift).

---

## 2. Chi phí ước tính

> **Ước tính, chưa kiểm chứng.** Kiểm tra lại bằng AWS Pricing Calculator cho region Singapore trước khi tạo.

| Thành phần | Cấu hình | USD/tháng nếu chạy 24/7 (ước tính) |
|---|---|---|
| EC2 | 4 vCPU / 16 GB (ví dụ m6i.xlarge) | ~170–180 |
| *hoặc* EC2 | 2 vCPU / 8 GB, nếu đo thấy đủ RAM (xem bước 0.1) | ~85–90 |
| EBS gp3 | 60 GB | ~6 |
| Public IPv4 (Elastic IP) | 1 | ~4 |
| RDS | db.t4g.micro, 20 GB, 1 AZ | ~20 |
| S3 + CloudFront | vài GB, ít truy cập | < 2 |
| **Tổng khi chạy** | | **~115 (8 GB) đến ~210 (16 GB)** |
| **Khi `app` đã destroy** | còn Elastic IP, S3, snapshot RDS | **~5** |

Cách dùng tiết kiệm nhất là chỉ bật `app` trong những đợt cần demo, kiểm thử hay bảo vệ (mục 7.2).
Nếu tài khoản AWS mới, kiểm tra credit Free Tier hiện có ở trang Billing.

---

## 3. Giai đoạn 0 — Chuẩn bị (chưa tốn tiền)

### 0.1 Đo RAM/CPU thực tế của AI service [Bạn – máy local]

Kích thước EC2 phụ thuộc số này; hiện **NOT VERIFIED**.

```powershell
cd ivpds-backend
docker compose up -d
docker stats --no-stream        # ghi lại MEM USAGE của ivpds-ai và ivpds-backend
```

Sau đó upload một cuộc gọi tiếng Việt và một cuộc gọi tiếng Anh (2–3 phút) qua app, chạy lại `docker stats` trong lúc
đang phân tích, ghi lại RAM cao nhất. Gửi số liệu cho Claude để chốt `instance_type` trong Terraform.

### 0.2 Sửa code và viết hạ tầng [Claude] — cần bạn duyệt

| Mã | Repo | Thay đổi | Lý do |
|---|---|---|---|
| C1 | ivpds-backend | Cờ `REGISTRATION_REQUIRE_APPROVAL` (mặc định `false`, dev không đổi). Khi `true`: tài khoản mới ở trạng thái `LOCKED`, API đăng ký **không trả token** mà trả `202` + mã `ACCOUNT_PENDING_APPROVAL`. Có test | Q3: chờ admin duyệt. Hiện đăng ký trả token và đăng nhập ngay |
| C2 | ivpds-user-app | Màn hình đăng ký xử lý `202`: báo "Đăng ký thành công, vui lòng chờ quản trị viên duyệt" rồi về màn hình đăng nhập | Đi cùng C1 |
| C3 | IVPDS-Infrastructure | `terraform/` (3 stack), `compose/`, `caddy/Caddyfile`, các script, `README.md` | Hạ tầng và file chạy trên máy chủ (mục 9). Claude chạy `terraform fmt` + `terraform validate`, không `apply` |

Kết quả kiểm tra (2026-12-12, trên máy dev; chưa chạy trên AWS):

| Mã | Nhánh | Kiểm tra | Kết quả |
|---|---|---|---|
| C1 | `ivpds-backend` / `registration-approval` | `mvnw test` (JDK 25, `--release 21`, Testcontainers) | **204/204 đạt**, gồm 5 test mới `RegistrationApprovalIntegrationTest` |
| C2 | `ivpds-user-app` / `registration-approval` | `npm test`, `typecheck`, `eslint` | **289/289 đạt**, gồm 3 test mới `RegisterScreen.test.tsx`; typecheck + lint sạch |
| C3 | `IVPDS-Infrastructure` / `aws-deploy` | `terraform fmt -check`, `terraform validate` (3 stack, Terraform 1.15.5, AWS provider 6.75.0); `shellcheck` 5 script bash; `docker compose config`; parse 2 script PowerShell; tạo manifest trên Windows rồi `sha256sum --check` trên Linux (có thử file bị sửa); `render-env.sh` với lệnh `aws` giả (thiếu giá trị / đủ / có dấu nháy); CloudFront Function với 6 đường dẫn | **Đạt hết.** `terraform plan/apply` **NOT VERIFIED** (cần tài khoản AWS) |

Không cần sửa code cho:
- **S3**: backend đã hỗ trợ, chỉ đổi biến môi trường.
- **Tắt Swagger**: dùng biến `SPRINGDOC_API_DOCS_ENABLED=false` và `SPRINGDOC_SWAGGER_UI_ENABLED=false`.

Tài khoản admin duyệt người dùng bằng chức năng **mở khóa** đã có trên admin web.

### 0.3 Chốt nhánh code [Bạn]

Merge các nhánh đang làm (`admin-report-audio`, `auto-call-language`) vào `main` của từng repo, cùng với C1–C3.
Máy chủ chỉ deploy từ `main`.

### 0.4 Tài khoản AWS và công cụ [Bạn – AWS + máy local]

Các bước này làm tay một lần; Terraform không làm thay.

1. Đăng nhập **root**:
   - bật **MFA** cho root;
   - không dùng root cho việc hằng ngày nữa.
2. **IAM Identity Center** (hoặc IAM → Users): tạo user cho bạn với quyền `AdministratorAccess`, bật MFA, từ đây dùng user này.
3. Cài công cụ trên Windows:
   ```powershell
   winget install Amazon.AWSCLI
   winget install Hashicorp.Terraform      # cần >= 1.11
   aws configure sso                       # hoặc aws configure, với user ở bước 2; đặt tên profile: ivpds
   terraform -version
   ```
   Terraform và CLI đều dùng profile `ivpds`: `$env:AWS_PROFILE = "ivpds"` trước khi chạy lệnh.
4. Budget cảnh báo chi phí do Terraform tạo ở bước 1.2. Bạn chỉ cần nhập email nhận cảnh báo vào `terraform.tfvars`.

### 0.5 Mật khẩu và khóa bí mật [Bạn]

**Không dùng lại** giá trị trong `.env.example` (`22102003`, `change-me-...`). Chuẩn bị trước:
- `ADMIN_PASSWORD`: mật khẩu mạnh, bạn tự nhớ;
- **mật khẩu ứng dụng Gmail** (Google Account → Security → 2-Step Verification → App passwords) cho `MAIL_PASSWORD`.

`JWT_SECRET`, `AI_API_KEY`, `DB_PASSWORD` không cần tự nghĩ: script ở bước 1.3 tự sinh ngẫu nhiên (40 chữ và số, bộ sinh
an toàn mật mã, hợp lệ với RDS).

Các giá trị này **không bao giờ** nằm trong file Terraform hay Terraform state. Chúng được nhập thẳng vào SSM ở bước 1.3.

---

## 4. Giai đoạn 1 — Backend + AI

### 1.1 Stack `bootstrap`: nơi lưu Terraform state [Bạn – Terraform]

Chạy **một lần duy nhất**.

```powershell
cd IVPDS-Infrastructure\terraform\bootstrap
terraform init
terraform apply          # đọc kế hoạch, gõ yes
```

Kết quả: bucket `ivpds-tfstate-cs26` (riêng tư, versioning, mã hóa). Hai stack còn lại lưu state ở đây,
có khóa (`use_lockfile`), nên cả nhóm dùng chung được mà không ghi đè lên nhau.
State chỉ chứa mô tả hạ tầng, **không** chứa mật khẩu (bước 0.5).

### 1.2 Stack `base` [Bạn – Terraform]

```powershell
cd ..\base
copy terraform.tfvars.example terraform.tfvars     # điền: email nhận cảnh báo budget, hạn mức budget (USD)
terraform init
terraform apply                                     # admin_web = "off" ở GĐ1
```

Terraform tạo:

| Tài nguyên | Cấu hình | Tương đương trên Console |
|---|---|---|
| S3 `ivpds-audio-cs26` | Chặn public, mã hóa SSE-S3, **versioning** | S3 → Create bucket |
| S3 `ivpds-models-cs26` | Chặn public, mã hóa, **versioning** (mục 8) | như trên |
| S3 `ivpds-admin-web-cs26` | Chặn public, chỉ CloudFront đọc được (GĐ2) | như trên |
| IAM role `ivpds-ec2-role` + instance profile | `AmazonSSMManagedInstanceCore`; đọc `ivpds-models-cs26`; đọc SSM `/ivpds/prod/*` | IAM → Roles |
| IAM user `ivpds-backend-s3` | Không đăng nhập Console; chỉ `ListBucket` / `Get` / `Put` / `DeleteObject` trên `ivpds-audio-cs26`. **Access key không do Terraform tạo** (bước 1.3) | IAM → Users |
| Security group `ivpds-web-sg` | Inbound 80, 443 từ mọi nơi. **Không** mở 22, 8080, 8000 | EC2 → Security Groups |
| Security group `ivpds-db-sg` | Inbound 5432 chỉ từ `ivpds-web-sg` | như trên |
| Elastic IP `ivpds-ip` | Chưa gắn vào máy nào | EC2 → Elastic IPs |
| Budget `ivpds-monthly` | Cảnh báo email ở 50%, 80%, 100% | Billing → Budgets |

Ghi lại output: `elastic_ip`.

### 1.3 Nhập giá trị bí mật [Bạn – AWS]

**a) Access key cho backend:** IAM → Users → `ivpds-backend-s3` → Security credentials → **Create access key**
(loại "Application running outside AWS").

**b) Deploy key GitHub**: chỉ cần nếu repo là **private**, để máy chủ tự clone code. GitHub không cho dùng một deploy
key cho hai repo, nên tạo 2 cặp khóa:

```powershell
ssh-keygen -t ed25519 -f ivpds-deploy-infra   -N '""' -C ivpds-deploy-infra
ssh-keygen -t ed25519 -f ivpds-deploy-backend -N '""' -C ivpds-deploy-backend
```

Nội dung file `.pub`: GitHub → repo `IVPDS-Infrastructure` (và `ivpds-backend`) → Settings → Deploy keys → Add,
**không** tick "Allow write access". File không có đuôi `.pub` là private key, dùng ở bước c.

**c) Chạy script nhập giá trị** (hỏi từng giá trị, mật khẩu được gõ ẩn):

```powershell
cd IVPDS-Infrastructure
$env:AWS_PROFILE = "ivpds"
.\scripts\set-secrets.ps1
```

| Tên (dưới `/ivpds/prod/`) | Kiểu | Giá trị |
|---|---|---|
| `JWT_SECRET`, `AI_API_KEY`, `DB_PASSWORD` | SecureString | Bấm Enter để script tự sinh |
| `ADMIN_EMAIL` | String | email admin |
| `ADMIN_PASSWORD` | SecureString | từ bước 0.5 |
| `STORAGE_ACCESS_KEY`, `STORAGE_SECRET_KEY` | SecureString | access key ở bước a |
| `MAIL_USER` | String | địa chỉ Gmail gửi mail |
| `MAIL_PASSWORD` | SecureString | Gmail app password |
| `GITHUB_DEPLOY_KEY_INFRA`, `GITHUB_DEPLOY_KEY_BACKEND` | SecureString | đường dẫn file private key ở bước b; Enter để bỏ qua nếu repo public |
| `DB_HOST` | String | **Terraform tự điền** ở bước 1.6 |

Xong thì **xóa 2 file private key** trên máy. Đổi một giá trị sau này: `.\scripts\set-secrets.ps1 -Only MAIL_PASSWORD`.

Phải xong bước này **trước bước 1.6**: máy chủ đọc deploy key ngay lần khởi động đầu tiên.

### 1.4 Upload model [Bạn – máy local]

Chỉ upload model đang dùng (~2,4 GB). Không upload `ai/data` hay các model thử nghiệm.
Trước khi upload, tạo file checksum `MANIFEST.sha256` cho mỗi thư mục model (mục 8.4).

```powershell
cd ivpds-backend\ai\models
..\..\..\IVPDS-Infrastructure\scripts\models-manifest.ps1 phobert-base-r6, distilroberta-en-all-r3, stt
aws s3 sync phobert-base-r6         s3://ivpds-models-cs26/phobert-base-r6
aws s3 sync distilroberta-en-all-r3 s3://ivpds-models-cs26/distilroberta-en-all-r3
aws s3 sync stt                     s3://ivpds-models-cs26/stt
```

### 1.5 DNS cho API [Bạn – Nhân Hòa]

Làm ngay sau bước 1.2, vì đã có Elastic IP, để DNS kịp lan truyền trong lúc làm các bước khác.
Vào trang quản lý **bản ghi DNS** của `captonse.site` (không phải trang đổi Name Server):

| Host | Loại | Giá trị | TTL |
|---|---|---|---|
| `api` | A | `elastic_ip` ở bước 1.2 | 300 |

Kiểm tra: `nslookup api.captonse.site` trả về đúng IP. Có thể mất từ vài phút đến 1 giờ.
**Phải xong bước này trước bước 1.7**, nếu không Caddy không xin được chứng chỉ HTTPS.

### 1.6 Stack `app` [Bạn – Terraform]

```powershell
cd ..\..\IVPDS-Infrastructure\terraform\app
copy terraform.tfvars.example terraform.tfvars     # instance_type theo bước 0.1
terraform init
terraform apply
```

Mật khẩu DB **không** nằm trong file nào: Terraform đọc `/ivpds/prod/DB_PASSWORD` từ SSM ngay lúc chạy và truyền vào
RDS qua tham số write-only, nên mật khẩu không bị ghi vào state (cần Terraform ≥ 1.11; xem mục 10).

Terraform tạo:

| Tài nguyên | Cấu hình |
|---|---|
| RDS `ivpds-db` | PostgreSQL 17, `db.t4g.micro`, gp3 20 GB (tối đa 50 GB), Single-AZ, **không public**, SG `ivpds-db-sg`, database `ivpds`, user `ivpds`, backup tự động 7 ngày, bắt buộc SSL. Khi destroy: **tự chụp snapshot cuối**. Có biến `db_restore_snapshot` để dựng lại từ snapshot |
| EC2 `ivpds-app` | Ubuntu 24.04 x86, `instance_type` theo bước 0.1, gp3 60 GB, SG `ivpds-web-sg`, role `ivpds-ec2-role`, không key pair. `user_data` cài sẵn Docker, git, AWS CLI và clone `IVPDS-Infrastructure` vào `/opt/ivpds` bằng deploy key trong SSM |
| Gắn Elastic IP | Elastic IP của `base` gắn vào `ivpds-app` |
| SSM `/ivpds/prod/DB_HOST` | Endpoint của RDS |

Tạo RDS mất 5–10 phút. Bảng trong DB do Flyway tạo khi backend khởi động lần đầu.

### 1.7 Chạy ứng dụng trên máy chủ [Bạn – máy chủ]

AWS Console → EC2 → `ivpds-app` → **Connect → Session Manager → Connect**, rồi chạy:

```bash
sudo -i
tail -n 3 /var/log/ivpds-user-data.log      # phải có dòng "ivpds user_data done" (2–5 phút sau khi máy chạy)
/opt/ivpds/IVPDS-Infrastructure/scripts/bootstrap-server.sh
```

`bootstrap-server.sh` làm lần lượt:
- clone `ivpds-backend` (bằng deploy key trong SSM nếu có, không thì HTTPS);
- `sync-models.sh`: S3 → `/opt/ivpds/models`, kiểm tra checksum, sai thì dừng;
- `render-env.sh`: SSM `/ivpds/prod/*` → `/opt/ivpds/.env` (quyền 600), thiếu giá trị thì dừng và nói thiếu gì;
- `deploy.sh`: `git pull` + `docker compose up --build`, chờ mọi service `healthy` (tối đa 15 phút).

Chạy lại script này an toàn: bước nào đã xong thì bỏ qua hoặc làm lại đúng phần của nó.
Lần build đầu mất khoảng 15–25 phút, vì image AI tải ~3 GB để chuyển đổi PhoWhisper.

### 1.8 Kiểm tra GĐ1 [Bạn + Claude]

| # | Kiểm tra | Kỳ vọng |
|---|---|---|
| 1 | `docker compose -p ivpds ps` | `caddy`, `backend`, `ai` đều `healthy`/`running` |
| 2 | Trình duyệt: `https://api.captonse.site/actuator/health` | `{"status":"UP"}`, có ổ khóa HTTPS |
| 3 | `https://api.captonse.site/swagger-ui.html` | **Không** mở được (đã tắt) |
| 4 | `docker compose -p ivpds exec ai sh -c 'python -c "import os,urllib.request as u; print(u.urlopen(u.Request(\"http://127.0.0.1:8000/v1/info\", headers={\"X-API-Key\": os.environ[\"AI_API_KEY\"]})).read().decode())"'` | `vi` và `en` đều sẵn sàng, NLP model `READY` |
| 5 | App trên máy bạn, `.env` trỏ `https://api.captonse.site`: đăng ký | Báo chờ duyệt; đăng nhập báo tài khoản bị khóa |
| 6 | Đăng nhập admin, mở khóa tài khoản đó (gọi API hoặc chờ GĐ2) | Đăng nhập app được |
| 7 | Upload một cuộc gọi tiếng Việt và một tiếng Anh | Có transcript, risk score; file nằm trong `ivpds-audio-cs26` |
| 8 | Quên mật khẩu | Mail tới hộp thư thật |
| 9 | Khởi động lại EC2 (Stop → Start) | Mọi thứ tự chạy lại, dữ liệu còn nguyên |
| 10 | `terraform plan` ở `base` và `app` | `No changes` (không có lệch) |

---

## 5. Giai đoạn 2 — Admin web

Toàn bộ GĐ2 nằm trong stack `base`, bật bằng biến `admin_web`. Biến này có 3 bước (`off` → `cert` → `on`),
vì chứng chỉ phải được xác minh qua DNS ở Nhân Hòa trước khi tạo CloudFront.

### 2.1 Xin chứng chỉ [Bạn – Terraform + Nhân Hòa]

```powershell
cd IVPDS-Infrastructure\terraform\base
terraform apply -var admin_web=cert
```

Terraform tạo chứng chỉ ACM cho `admin.captonse.site` ở **us-east-1** (CloudFront chỉ nhận chứng chỉ ở region này),
rồi in output `acm_validation_record` (name, value).

Ở Nhân Hòa, thêm bản ghi **CNAME**:
- host = name **bỏ đuôi** `.captonse.site`;
- giá trị = value.

Giữ nguyên bản ghi này mãi để ACM tự gia hạn.

### 2.2 Tạo CloudFront [Bạn – Terraform]

Sau khi thêm bản ghi (vài phút):

```powershell
terraform apply -var admin_web=on      # chờ ACM xác minh xong (tối đa ~30 phút) rồi mới tạo CloudFront
```

Đặt `admin_web = "on"` trong `terraform.tfvars` để các lần `apply` sau không cần gõ lại.

Terraform tạo:

| Thành phần | Cấu hình |
|---|---|
| Origin access control | CloudFront đọc `ivpds-admin-web-cs26`; bucket policy chỉ cho đúng distribution này |
| CloudFront Function `ivpds-spa-rewrite` | Đường dẫn không có đuôi file (ví dụ `/users/123`) đổi thành `/index.html`. Không dùng "Custom error responses", vì chúng áp dụng cả cho `/api/*` và sẽ biến lỗi 404/403 của backend thành trang HTML |
| Behavior mặc định | Origin S3; Redirect HTTP → HTTPS; cache `CachingOptimized`; gắn function ở trên |
| Behavior `/api/*` | Origin `api.captonse.site` (HTTPS only, response timeout 60 s); mọi method; cache **`CachingDisabled`**; origin request **`AllViewerExceptHostHeader`** |
| Tên miền | `admin.captonse.site` + chứng chỉ ở bước 2.1; default root object `index.html` |

Ghi lại output: `cloudfront_domain` (dạng `dxxxx.cloudfront.net`) và `cloudfront_id`.

### 2.3 DNS cho admin [Bạn – Nhân Hòa]

| Host | Loại | Giá trị |
|---|---|---|
| `admin` | CNAME | `cloudfront_domain` |

### 2.4 Build và upload [Bạn – máy local]

```powershell
cd ivpds-admin-web
npm ci
npm run build
aws s3 sync dist s3://ivpds-admin-web-cs26 --delete
aws cloudfront create-invalidation --distribution-id <cloudfront_id> --paths "/*"
```

Admin web không cần biến môi trường lúc build, vì nó gọi `/api/v1` cùng origin.
Nội dung trang web không do Terraform quản lý (Terraform chỉ tạo hạ tầng).

### 2.5 Kiểm tra GĐ2

| # | Kiểm tra | Kỳ vọng |
|---|---|---|
| 1 | `https://admin.captonse.site` | Trang đăng nhập, HTTPS hợp lệ |
| 2 | Đăng nhập bằng `ADMIN_EMAIL`/`ADMIN_PASSWORD` | Vào dashboard |
| 3 | Tải lại trang (F5) ở một trang con | Không lỗi 403/404 |
| 4 | Danh sách người dùng: mở khóa tài khoản chờ duyệt | Người đó đăng nhập app được |
| 5 | Chi tiết cuộc gọi bị báo cáo: phát audio | Nghe được |
| 6 | Đăng nhập bằng tài khoản USER thường | Bị từ chối |

---

## 6. Giai đoạn 3 — App mobile

Trước khi build APK, app vẫn dùng được với hệ thống thật: đặt `EXPO_PUBLIC_API_URL=https://api.captonse.site` trong
`ivpds-user-app/.env`, rồi `npm run android` như bình thường.

Build APK để người khác tự cài [Bạn + Claude]. Chọn một trong hai cách khi tới giai đoạn này:

| Cách | Ưu điểm | Nhược điểm |
|---|---|---|
| **EAS Build** (dịch vụ build của Expo, có gói miễn phí) | Không cần cài Android SDK; ra file APK tải về được | Mã nguồn được gửi lên máy chủ của Expo; cần tài khoản Expo và `eas.json` |
| **Build trên máy** (`expo prebuild` + Gradle `assembleRelease`) | Mã nguồn không rời máy | Cần Android SDK/JDK, tự tạo và giữ keystore ký app |

Cả hai đều gắn sẵn `https://api.captonse.site` vào APK.
Push notification giữ tắt (`PUSH_ENABLED=false`); muốn bật thì cần cấu hình Firebase riêng, chưa nằm trong kế hoạch này.

Kiểm tra: cài APK trên một điện thoại khác (không cắm vào máy tính, dùng 4G), rồi đăng ký → chờ duyệt → upload → xem kết quả.

---

## 7. Vận hành

### 7.1 Việc thường ngày

| Việc | Cách làm |
|---|---|
| Cập nhật backend/AI | Merge vào `main` → Session Manager → `/opt/ivpds/IVPDS-Infrastructure/scripts/deploy.sh` |
| Đổi model / quay lại model cũ | Theo mục 8.3 |
| Cập nhật admin web | Lặp lại bước 2.4 |
| Đổi hạ tầng (loại EC2, dung lượng…) | Sửa `.tf`/`tfvars` → `terraform plan` (đọc kỹ, nhất là dòng **destroy/replace**) → `terraform apply` |
| Đổi mật khẩu/khóa | Sửa trong Parameter Store → `render-env.sh` → `deploy.sh` |
| Xem log | `docker compose -p ivpds logs -f backend` (hoặc `ai`, `caddy`) |
| Sao lưu | RDS tự backup 7 ngày; audio có versioning trên S3. Trước đợt demo quan trọng: tạo **RDS snapshot** thủ công |

### 7.2 Tắt và dựng lại để tiết kiệm

**Tắt** (khi không dùng vài ngày trở lên):

```powershell
cd IVPDS-Infrastructure\terraform\app
terraform destroy        # RDS tự chụp snapshot cuối; ghi lại tên snapshot trong output
```

Còn lại: S3 (audio, model, admin web), Elastic IP, CloudFront, snapshot RDS, khoảng 5 USD/tháng.
Admin web vẫn mở được nhưng không đăng nhập được (backend tắt).

**Dựng lại** (khoảng 30–40 phút):

```powershell
terraform apply -var db_restore_snapshot=<tên snapshot>
```

Sau đó vào Session Manager chạy `bootstrap-server.sh` (bước 1.7). Dữ liệu trở lại nguyên vẹn; IP và DNS không đổi.
Phần lâu nhất là build lại image AI; hướng nâng cấp là CI/CD + ECR để máy chủ chỉ kéo image về.

**Chỉ tắt vài giờ:** Stop EC2 trên Console là đủ (không cần destroy). RDS có thể Stop, AWS tự bật lại sau 7 ngày.
Stop/Start không làm lệch Terraform.

### 7.3 Gỡ bỏ toàn bộ

Theo thứ tự:
1. `app`: `terraform destroy`.
2. `base`:
   - đặt `admin_web = "off"`, `apply`;
   - làm rỗng 3 bucket (`aws s3 rm s3://<bucket> --recursive`, rồi xóa các phiên bản cũ trên Console);
   - `terraform destroy`.
3. Xóa snapshot RDS cuối nếu không cần giữ.
4. `bootstrap`: `terraform destroy`.
5. Xóa bản ghi DNS ở Nhân Hòa và deploy key trên GitHub.

---

## 8. Quản lý model AI

### 8.1 Các model và nơi lưu

| Model | Dung lượng | Nơi lưu trên AWS | Thông tin truy xuất có sẵn |
|---|---|---|---|
| PhoWhisper-medium (STT tiếng Việt) | ~3 GB lúc build | **Trong image AI**: `ai/Dockerfile` ghim commit Hugging Face | Commit trong Dockerfile |
| Whisper tiếng Anh + phát hiện ngôn ngữ (`stt/`) | 1,6 GB | `s3://ivpds-models-cs26/stt/` | `PROVENANCE.json`: nguồn, commit, license, SHA-256 |
| NLP tiếng Việt `phobert-base-r6` | 517 MB | `s3://ivpds-models-cs26/phobert-base-r6/` | `nlp_config.json` (phiên bản, model gốc + commit, ngôn ngữ, ngưỡng), `training_log.json` |
| NLP tiếng Anh `distilroberta-en-all-r3` | 317 MB | `s3://ivpds-models-cs26/distilroberta-en-all-r3/` | như trên |

Đã có sẵn trong code, không cần làm thêm:
- Mỗi kết quả phân tích lưu phiên bản đã dùng: `risk_results.nlp_model_version`, `ruleset_version`,
  `risk_engine_version`, và `stt_model` của transcript. Kết quả cũ luôn truy ngược được về model đã tạo ra nó.
- AI service không nạp model sai ngôn ngữ, và báo `UNAVAILABLE` khi thiếu model (không trả kết quả giả).
- `/v1/info` cho biết model nào đang chạy.

### 8.2 Quy tắc

1. **Không ghi đè.** Mỗi model mới là **một thư mục mới** trên S3, đặt theo tên phiên bản (`phobert-base-r7`,
   `distilroberta-en-all-r4`…). Không sửa file trong thư mục đã có.
2. Bucket bật **Versioning** (Terraform, bước 1.2): lỡ xóa hay ghi đè vẫn khôi phục được.
3. Chỉ đưa lên S3 model **đã có báo cáo đánh giá** trong `ivpds-backend/docs/` và **đã được user chọn**,
   như bản r3 tiếng Anh. Không upload `ai/data` hay model thử nghiệm.
4. Model **không bao giờ** nằm trong git hay GitHub (dung lượng, và license của dataset).
5. Model được chọn bằng biến môi trường, không sửa code:
   `AI_NLP_MODEL_NAME` (tiếng Việt), `AI_NLP_MODEL_NAME_EN` (tiếng Anh), đặt trong `compose/models.env`.
6. Trên máy chủ giữ cả bản đang chạy lẫn bản trước đó, để quay lại không cần tải lại.

### 8.3 Đổi model và quay lại bản cũ

```text
[Bạn – local]   models-manifest.ps1 <thư mục mới>  →  aws s3 sync <thư mục mới> s3://ivpds-models-cs26/<thư mục mới>
[Bạn – git]     sửa AI_NLP_MODEL_NAME(_EN) trong compose/models.env, commit lên main
[Bạn – máy chủ] ./scripts/sync-models.sh           # lấy models.env mới, tải về + kiểm tra checksum; sai thì dừng
                ./scripts/deploy.sh
[Kiểm tra]      /v1/info báo đúng phiên bản mới, NLP = READY
                chạy 2–3 cuộc gọi mẫu đã biết kết quả (một bình thường, một lừa đảo) cho mỗi ngôn ngữ
                kết quả mới có nlp_model_version đúng phiên bản mới
```

**Quay lại bản cũ:** đổi biến về tên cũ rồi `./scripts/deploy.sh`, mất khoảng 1–2 phút.
Kết quả đã phân tích bằng bản mới vẫn giữ nguyên, kèm phiên bản đã tạo ra chúng.

**Đổi PhoWhisper:** sửa `PHOWHISPER_REVISION` trong `ai/Dockerfile` của repo backend, rồi deploy (image được build lại).

### 8.4 Kiểm tra toàn vẹn (checksum)

- `scripts/models-manifest.ps1` (chạy trên Windows trước khi upload): tạo `MANIFEST.sha256` trong mỗi thư mục model,
  liệt kê SHA-256 của mọi file.
- `scripts/sync-models.sh` (trên máy chủ): sau khi tải, chạy `sha256sum -c MANIFEST.sha256` cho từng thư mục.
  Thiếu file hoặc sai checksum thì **dừng và không deploy**.

### 8.5 So với thực tế

Hệ thống lớn thường dùng **model registry** (MLflow, SageMaker Model Registry): có giao diện, quy trình duyệt,
và triển khai A/B nhiều model cùng lúc. Với 2 model NLP và đội 5 người, cách ở trên đã đủ ba điều cốt lõi:
biết model nào đang chạy, truy ngược được mọi kết quả, quay lại bản cũ được. MLflow là hướng nâng cấp sau này.

---

## 9. Nội dung repo IVPDS-Infrastructure (C3)

```text
IVPDS-Infrastructure/
├── PLAN_DEPLOY_AWS.md
├── README.md                      # hướng dẫn ngắn: lệnh thường dùng, xử lý sự cố
├── .gitignore                     # *.tfstate*, .terraform/, terraform.tfvars, khóa SSH, .env
├── .gitattributes                 # file chạy trên Linux luôn giữ xuống dòng LF
├── terraform/
│   ├── bootstrap/main.tf          # bucket state (state cục bộ của riêng stack này)
│   ├── base/                      # versions.tf (backend S3, provider ap-southeast-1 + us-east-1), variables.tf,
│   │                              # s3.tf, iam.tf, network.tf (SG + Elastic IP), budget.tf,
│   │                              # admin_web.tf (ACM + CloudFront), outputs.tf, terraform.tfvars.example
│   ├── app/                       # versions.tf, variables.tf, rds.tf, ec2.tf, user_data.sh, outputs.tf,
│   │                              # terraform.tfvars.example
│   └── functions/spa-rewrite.js   # CloudFront Function
├── compose/
│   ├── compose.prod.yml           # caddy + backend + ai; build từ ../../ivpds-backend
│   └── models.env                 # model AI đang dùng (mục 8)
├── caddy/Caddyfile                # api.captonse.site → backend:8080 (WebSocket tự động), giới hạn body 52 MB
└── scripts/
    ├── set-secrets.ps1            # (Windows) nhập bí mật vào Parameter Store, tự sinh khóa ngẫu nhiên
    ├── models-manifest.ps1        # (Windows) tạo MANIFEST.sha256 cho thư mục model trước khi upload
    ├── bootstrap-server.sh        # lần đầu trên máy mới: clone backend → 3 script dưới
    ├── sync-models.sh             # S3 → /opt/ivpds/models, kiểm tra checksum
    ├── render-env.sh              # SSM /ivpds/prod/* → /opt/ivpds/.env
    └── deploy.sh                  # git pull + compose up --build + chờ healthy
```

`terraform.tfvars` không commit (có email). Commit file `.example`.
Phiên bản Terraform (`>= 1.11`) và provider (`aws ~> 6.0`, `random ~> 3.6`) được ghim trong `versions.tf`.
Khi chạy `terraform init` lần đầu, commit file `.terraform.lock.hcl` sinh ra (khóa đúng phiên bản provider cho cả nhóm).

Biến môi trường chính của backend trong `compose.prod.yml`:

```text
DB_URL=jdbc:postgresql://${DB_HOST}:5432/ivpds?sslmode=require   # RDS PG17 bắt buộc SSL
STORAGE_ENDPOINT=https://s3.ap-southeast-1.amazonaws.com
STORAGE_REGION=ap-southeast-1
STORAGE_PATH_STYLE=false
STORAGE_BUCKET=ivpds-audio-cs26
AI_BASE_URL=http://ai:8000
REGISTRATION_REQUIRE_APPROVAL=true
SPRINGDOC_API_DOCS_ENABLED=false
SPRINGDOC_SWAGGER_UI_ENABLED=false
MAIL_HOST=smtp.gmail.com  MAIL_PORT=587  MAIL_SMTP_AUTH=true  MAIL_SMTP_STARTTLS=true
```

---

## 10. Rủi ro và điểm chưa kiểm chứng

| Mục | Trạng thái | Xử lý |
|---|---|---|
| RAM/CPU cần cho AI | NOT VERIFIED | Bước 0.1 trước khi chọn `instance_type` |
| Tốc độ phân tích trên EC2 | NOT VERIFIED | Đo ở bước 1.8 #7; cuộc gọi dài có thể mất vài phút (AI xử lý lần lượt) |
| Mật khẩu RDS qua tham số write-only (`password_wo`) đọc từ SSM bằng ephemeral resource, không vào state | PARTIALLY VERIFIED: schema AWS provider 6.75.0 có `password_wo` (write-only) và ephemeral `aws_ssm_parameter`; `terraform validate` đạt. Chưa `apply` thật | Kiểm tra ở bước 1.6: sau `apply`, state không có mật khẩu (`terraform state show aws_db_instance.this`) |
| Dựng lại RDS từ snapshot với `password_wo` | NOT VERIFIED | Lần dựng lại đầu tiên: nếu backend không đăng nhập được DB, tăng `db_password_version` rồi `apply` để gửi lại mật khẩu |
| CloudFront chuyển header `Authorization` về backend với `AllViewerExceptHostHeader` + `CachingDisabled` | NOT VERIFIED | Nếu admin web bị 401 dù đăng nhập đúng: tạo cache policy riêng TTL 0 có header `Authorization` |
| Request admin dài hơn 60 s (tải audio lớn) qua CloudFront | Rủi ro thấp | Nếu gặp lỗi 504: xin AWS tăng origin timeout |
| Sửa tay trên Console làm lệch Terraform | Quy tắc nhóm | Chỉ sửa qua `.tf`; `terraform plan` định kỳ phải ra `No changes` |
| `terraform apply` vô tình thay thế (replace) EC2 hoặc RDS | Rủi ro | Luôn đọc `plan` trước; RDS có snapshot cuối; EC2 bỏ qua thay đổi AMI/`user_data` (`ignore_changes`) |
| Gmail SMTP giới hạn số mail/ngày | Chấp nhận cho closed beta | Chuyển sang Amazon SES nếu public |
| Dataset license UNKNOWN | Chấp nhận khi **private/closed beta** | Không public trước khi giải quyết license |
| Một EC2 duy nhất (không dự phòng) | Chấp nhận cho đồ án | Dữ liệu an toàn ở RDS/S3; máy hỏng thì `terraform apply` + `bootstrap-server.sh` |

---

## 11. Thứ tự thực hiện và điểm dừng

```text
0.1 đo RAM ─► [DỪNG: chốt instance_type]
0.2 C1–C3 (Claude) ─► [DỪNG: bạn review + merge]
0.3–0.5 ─► 1.1 bootstrap ─► 1.2 base ─► 1.3 bí mật ─► 1.4 model ─► 1.5 DNS api
        ─► 1.6 app ─► 1.7 máy chủ ─► 1.8 kiểm tra ─► [DỪNG: GĐ1 đạt]
2.1 cert + DNS ─► 2.2 CloudFront ─► 2.3 DNS admin ─► 2.4 upload ─► 2.5 kiểm tra ─► [DỪNG: GĐ2 đạt]
3 (app) ─► xong
```

Hướng nâng cấp sau này (không nằm trong kế hoạch này): CI/CD bằng GitHub Actions + ECR, CloudWatch Alarms,
môi trường staging, MLflow.
