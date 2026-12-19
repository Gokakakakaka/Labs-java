# Лаб. 5: TLS

1. Положите предоставленные `root.crt` и `ca.p12` (alias `courseca`, пароль `courseCAPass`) в папку `certs/`
   (без них скрипт создаст временные заглушки), затем: `./certs/generate.sh`
   Скрипт выпустит `certs/server.p12` (конечный сертификат, подписан courseca, CN=localhost, SAN localhost/127.0.0.1)
   и скопирует его в `src/main/resources/tls/server.p12`.
2. TLS включён в `application.yml` (`server.ssl.*`), сервис слушает https://localhost:8443
3. Доверие корню:
   - Windows: `certutil -addstore -f Root certs\root.crt` (или двойной клик -> Установить -> «Доверенные корневые центры сертификации»)
   - macOS: `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain certs/root.crt`
   - Linux/Chrome: Настройки -> Безопасность -> Сертификаты -> Центры сертификации -> Импорт `root.crt`
   - Firefox: Настройки -> Сертификаты -> Центры сертификации -> Импорт
   Перезапустите браузер.
4. Проверка: `curl --cacert certs/root.crt https://localhost:8443/auth/...`
