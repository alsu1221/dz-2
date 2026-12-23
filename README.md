# dz-2 — FastAPI DevOps Demo

Python 3.12 · FastAPI · Uvicorn · SQLite · Docker Engine / Compose v2 · GitHub Actions.

Репозиторий: https://github.com/alsu1221/dz-2 (планируется private).
Целевой сервер: Ubuntu 24.04 LTS, TCP-порт 8000. Приложение запускается от appuser (UID 10001), база хранится в именованном томе Docker.

## 1. Структура

```text
dz-2/
├── app/main.py
├── requirements.txt
├── Dockerfile
├── docker-compose.yml
├── .env.example
├── .gitignore
├── .dockerignore
├── .github/workflows/deploy.yml
├── scripts/
│   ├── publish.sh
│   └── deploy.sh
├── tests/smoke_test.py
└── README.md
```

- GET / — статус приложения, окружение и время работы.
- GET /health — HTTP 200 при доступной SQLite и HTTP 503 при ошибке БД.
- GET /docs — интерактивная документация FastAPI.
- Dockerfile: multi-stage, непривилегированный пользователь appuser.
- Compose: 0,5 CPU, RAM 512 MiB, restart unless-stopped, healthcheck, постоянный том app_data.
- SECRET_KEY проверяется при запуске; демонстрационное API не реализует аутентификацию. Ключ не отправляется в HTTP-ответах.

## 2. Локальный запуск

Нужен Docker Engine / Docker Desktop с Docker Compose v2.

Linux / Bash:

```bash
cp .env.example .env
sed -i "s/SECRET_KEY=generate_me/SECRET_KEY=$(openssl rand -hex 32)/" .env
chmod 600 .env
docker compose config --quiet
docker compose up -d --build --wait
docker compose ps
curl -fsS http://localhost:8000/
curl -fsS http://localhost:8000/health
```

Windows / PowerShell (Docker Desktop запущен):

```powershell
$bytes = New-Object byte[] 32
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
$key = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
@("APP_ENV=production", "SECRET_KEY=$key", "HOST_PORT=8000") | Set-Content -Encoding ascii .env
docker compose config --quiet
docker compose up -d --build --wait
docker compose ps
Invoke-RestMethod http://localhost:8000/health
```

Пример ответа:

```json
{"status":"healthy","database":"sqlite_connected","timestamp":1798000000}
```

Значение timestamp меняется при каждом запросе.

Управление:

```bash
docker compose logs -f app
docker compose restart app
docker compose exec app id
docker compose down
```

Не используйте `docker compose down -v`, если нужно сохранить SQLite. Эта команда удаляет том и данные. Для серверного развёртывания применяются команды из раздела 5.

## 3. Публикация в GitHub

На своём компьютере установите Git и GitHub CLI, распакуйте ZIP, откройте терминал в корне проекта (там, где Dockerfile). Например, в PowerShell:

```powershell
gh auth login
gh auth refresh -h github.com -s workflow
gh auth setup-git
gh auth status
gh api user --jq '.login'
git init -b main
git add .
git status
git commit -m "feat: initial FastAPI DevOps project"
```

Войдите именно в аккаунт alsu1221. Если Git требует имя/email, задайте свой GitHub username и email из настроек аккаунта, например `git config user.name "alsu1221"` и `git config user.email "ВАШ_EMAIL"`.

Проверьте, существует ли целевой репозиторий:

```powershell
gh repo view alsu1221/dz-2
```

Если подтверждено, что репозитория ещё нет:

```powershell
gh repo create alsu1221/dz-2 --private --source=. --remote=origin --push
```

Если репозиторий уже есть и полностью пуст, используйте:

```powershell
git remote add origin https://github.com/alsu1221/dz-2.git
git push -u origin main
```

Если он непустой, не используйте force push и не удаляйте существующие файлы. Сначала клонируйте его в отдельную папку, проверьте содержимое, перенесите нужные файлы проекта (включая .github и файлы с точкой в начале имени), затем выполните git add, git commit, git push.

Проверки:

```powershell
git status
git log -1 --oneline
git remote -v
gh repo view alsu1221/dz-2 --json nameWithOwner,visibility,defaultBranchRef
gh run list --repo alsu1221/dz-2
```

На GitHub откройте репозиторий → Actions → CI/CD Pipeline - Build and Deploy. При отсутствии VPS задача test-and-build должна пройти, а deploy будет Skipped (сознательно отключён до настройки VPS). Это не подтверждает удалённое развёртывание.

## 4. Подготовка VPS и SSH-деплоя

Требуется Ubuntu 24.04 LTS с установленными Docker Engine, Compose v2, OpenSSH server, curl, python3 и flock; стандартный x86_64 VPS (образ собирается на x86_64 runner). Проверьте:

```bash
docker version
docker compose version
curl --version
python3 --version
command -v flock
```

Используйте отдельного непривилегированного пользователя (например, deploy) с настроенным SSH и доступом к Docker. Доступ к Docker daemon фактически даёт полномочия администратора хоста, поэтому выделите отдельную VPS под проект, не используйте чужие ключи и ограничьте доступ к этому пользователю.

Создайте отдельную пару SSH-ключей на доверенном компьютере для CI (не перезаписывайте существующие ключи):

```bash
ssh-keygen -t ed25519 -f ./dz-2-deploy-key -C "dz-2-github-actions" -N ""
```

Разместите только содержимое dz-2-deploy-key.pub в ~/.ssh/authorized_keys пользователя deploy на сервере, установите права 700 на ~/.ssh и 600 на authorized_keys. Приватный ключ храните только как GitHub Secret, никогда не добавляйте его в репозиторий.

На сервере через доверенную консоль проверьте публичный ключ SSH-хоста:

```bash
sudo cat /etc/ssh/ssh_host_ed25519_key.pub
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

В GitHub: Settings → Secrets and variables → Actions → Secrets → New repository secret.

| Имя секрета | Значение |
|---|---|
| SERVER_HOST | DNS-имя или IPv4-адрес VPS |
| SERVER_USER | deploy (или ваш пользователь) |
| SERVER_PORT | 22, если используется стандартный порт; необязательный секрет |
| SERVER_SSH_KEY | полное содержимое приватного ключа для CI |
| SERVER_KNOWN_HOSTS | доверенная строка known_hosts с публичным ключом SSH-хоста |
| APP_SECRET_KEY | результат openssl rand -hex 32 (64 шестнадцатеричных символа) |

SERVER_KNOWN_HOSTS для порта 22: `HOST ssh-ed25519 BASE64_KEY`; для нестандартного порта: `[HOST]:PORT ssh-ed25519 BASE64_KEY`. Подставьте реальный HOST и публичный ключ, полученный на сервере. Проверка SSH fingerprint обязательна; не отключайте StrictHostKeyChecking.

Создайте переменную репозитория в Settings → Secrets and variables → Actions → Variables:

- Name: DEPLOY_ENABLED
- Value: true

Запустите Actions → CI/CD Pipeline - Build and Deploy → Run workflow, ветка main. При следующих push в main деплой запускается автоматически. Workflow передаёт на VPS уже протестированный образ, а не собирает его повторно на сервере. Образ маркируется полным commit SHA.

Если порт 8000 должен быть доступен извне, согласуйте правила облачного firewall и Docker: Docker может публиковать порты в обход обычных правил UFW. Не открывайте демонстрационный HTTP API в интернет на реальных чувствительных данных; для публичного production-сервиса нужен HTTPS и отдельный контроль доступа.

## 5. Проверка и управление на сервере

После успешного Actions-деплоя:

```bash
cd ~/apps/dz-2/current
docker compose -p dz-2 --env-file .env -f docker-compose.yml ps
curl -fsS http://127.0.0.1:8000/health
docker compose -p dz-2 --env-file .env -f docker-compose.yml logs --tail=100 app
docker compose -p dz-2 --env-file .env -f docker-compose.yml restart app
```

Остановка без удаления данных:

```bash
docker compose -p dz-2 --env-file .env -f docker-compose.yml down
```

Повторный старт без сборки:

```bash
docker compose -p dz-2 --env-file .env -f docker-compose.yml up -d --no-build --pull never --wait
```

CI проверяет HTTP, UID appuser и сохранность SQLite после пересоздания контейнера. При неудачном деплое сценарий пытается восстановить предыдущий успешно работающий релиз; если это первый релиз, останавливает новый контейнер без удаления тома. Отдельно организуйте резервное копирование SQLite; откат образа сам по себе не откатывает данные.

## 6. Что показать преподавателю

1. Главная страница private-репозитория, список файлов, ветка main.
2. GitHub → Actions → конкретный запуск → результат test-and-build.
3. Логи шага Run integration tests: PASS, PASS non-root user: UID 10001, проверка постоянного тома.
4. При наличии Docker: вывод docker compose ps со статусом healthy и ответ /health.
5. При наличии VPS: успешная задача deploy и вывод проверки /health на сервере. Без VPS этот пункт отмечается как не выполненный.

Не показывайте на скриншотах содержимое .env, приватный SSH-ключ или значения GitHub Secrets.
