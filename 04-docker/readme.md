# 04 - Docker

Instala, verifica y actualiza Docker Engine utilizando el repositorio oficial de Docker.

## Objetivos

- Comprobar y reparar el repositorio oficial de Docker (incluyendo configuraciones deshabilitadas como `docker.list.disabled` o duplicadas).
- Configurar de forma idempotente la clave GPG (`/etc/apt/keyrings/docker.gpg`) y el repositorio para la arquitectura y codename actual de Ubuntu (`UBUNTU_CODENAME` / `VERSION_CODENAME`).
- Instalar o actualizar `docker-ce`, `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin` y `docker-compose-plugin` comparando las versiones instaladas frente a las candidatas de APT.
- Habilitar y arrancar el servicio `docker`.
- Configurar el usuario en el grupo `docker` (`02-post-install.sh`).

---

## Scripts

### 01-install.sh

Funciona tanto en instalaciones limpias de Ubuntu como en equipos donde Docker ya está instalado:

- Si Docker ya está presente, **no** termina de inmediato: valida la clave GPG, corrige repositorios deshabilitados/duplicados, ejecuta `apt update` y compara versiones instaladas frente a candidatas de APT con `dpkg-query`, `apt-cache policy` y `dpkg --compare-versions`.
- Si todos los paquetes están actualizados, no reinstala innecesariamente.
- Si APT no dispone de un candidato válido para algún paquete, informa el error y no afirma que Docker está actualizado.
- Nunca elimina imágenes, contenedores, volúmenes ni directorios de datos de Docker.

```bash
./01-install.sh
```

### 02-post-install.sh

Configura el grupo `docker` de forma idempotente y verifica que el servicio esté activo.

```bash
./02-post-install.sh
```

---

## Resultado esperado

Al finalizar:

- El repositorio oficial de Docker está activo y sin duplicados en `/etc/apt/sources.list.d/docker.list`.
- Docker Engine y Docker Compose están instalados y actualizados.
- El usuario podrá ejecutar Docker sin `sudo` (tras cerrar sesión y volver a iniciarla).
