# 09 - MongoDB Compass

Instala MongoDB Compass en Ubuntu como cliente gráfico para trabajar
con MongoDB Atlas.

## Objetivo

Este módulo instala únicamente MongoDB Compass.

No instala MongoDB Community Server porque el entorno utiliza
MongoDB Atlas como servicio de base de datos.

## Requisitos

- Ubuntu 24.04 LTS
- Arquitectura x86_64
- Conexión a Internet

## Scripts

### 01-install.sh

Resuelve automáticamente la última versión estable desde las releases oficiales de `mongodb-js/compass` (cuando `MONGODB_COMPASS_VERSION="latest"` en `user.conf`, o descarga la versión fija configurada), valida la estructura del `.deb` con `dpkg-deb --info` y lo instala con `apt`.

> **Nota sobre integridad:** MongoDB no publica archivos `.sha256` standalone para cada `.deb` de Compass; la integridad se apoya en HTTPS sobre el origen oficial y la validación del paquete `.deb`.

```bash
./01-install.sh
./02-post-install.sh
mongodb-compass --version
```
