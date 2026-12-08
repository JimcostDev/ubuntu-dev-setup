# Insomnia

Instala Insomnia como cliente para probar y depurar APIs.

Se utiliza principalmente para trabajar con APIs REST y otros servicios
durante el desarrollo.

Por defecto (`INSOMNIA_VERSION="latest"` en `user.conf`), `01-install.sh` resuelve automáticamente la última release estable `core@X.Y.Z` desde GitHub (`Kong/insomnia`), valida el `.deb` con `dpkg-deb --info` y lo instala con `apt`. También permite fijar una versión concreta en `user.conf`.

> **Nota sobre integridad:** `Kong/insomnia` no publica un archivo `SHA256SUMS` junto a sus `.deb` en GitHub Releases; la integridad se apoya en HTTPS sobre GitHub Releases y la validación del paquete `.deb`.

Las credenciales, tokens, API keys y demás información sensible no deben
almacenarse en este repositorio.
