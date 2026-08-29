# Cursor

Instalación y verificación de Cursor para Ubuntu.

Este módulo instala y configura:

- Cursor IDE
- Cursor Agent CLI

La instalación utiliza los mecanismos oficiales de Cursor.

## Estructura

14-cursor/
├── 01-install.sh
├── 02-post-install.sh
└── readme.md

## Instalación

Ejecutar los scripts en orden:

1. `01-install.sh` — Instala Cursor IDE.
2. `02-post-install.sh` — Verifica Cursor IDE y Cursor Agent CLI.

## Verificación

El módulo comprueba que Cursor y su CLI estén correctamente disponibles después de la instalación.

## Notas

El inicio de sesión en Cursor se realiza desde la propia aplicación o CLI y no forma parte de este módulo.

El módulo no almacena credenciales, tokens ni configuraciones privadas en el repositorio.
