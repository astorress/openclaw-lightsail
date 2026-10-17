# OpenClaw

> Estado: adaptado de una base que sí funcionaba con otro agente (Hermes Agent), pero **sin desplegar todavía**. Lo
> específico de OpenClaw sale de su documentación y no se ha probado; el primer `npm run deploy-app:dev` es la prueba real.

## Arquitectura

```mermaid
flowchart LR
    DEV[Dev container<br/>VS Code] -->|sls deploy| CFN
    DEV -->|npm run deploy-app:dev · SSH| VM
    ME[Control UI<br/>navegador] -->|túnel SSH -L 18789| FW
    TG[Telegram] <-->|HTTPS saliente| GW

    subgraph aws [AWS · stack infrastructure]
      CFN[CloudFormation] --> FW[Firewall Lightsail<br/>solo 22 ← tu IP]
      FW --> VM
      subgraph VM [Instancia Ubuntu 24.04 · IP estática]
        GW[🐳 gateway<br/>127.0.0.1:18789]
        VOL[(/opt/openclaw/data)]
        GW --- VOL
      end
      SNAP[(Snapshot diario)] -.-> VM
      SSM[(SSM: IP, nombre)]
    end

    GW -->|usuario IAM acotado| LLM[Amazon Bedrock · Claude Haiku]
```

| Pieza                     | Dónde                                      | Qué hace                                                                                                                    |
| ------------------------- | ------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------- |
| **Dev container**         | `.devcontainer.json`, `.docker/`           | Imagen con Node, Python, AWS CLI, Serverless, cfn-lint y Claude Code. Es donde se ejecuta todo lo demás                     |
| **Infraestructura**       | `serverless/infrastructure`                | Instancia Lightsail, IP estática, firewall (22 → tu IP), snapshot diario, parámetros SSM; el user data instala Docker       |
| **Contenedor del agente** | `app/`                                     | `Dockerfile` (imagen oficial `ghcr.io/openclaw/openclaw` + paquetes extra) y `docker-compose.yml` con el servicio `gateway` |
| **Despliegue**            | `scripts/lightsail.sh`, `app/env.template` | Renderiza `app/.env` y la configuración, sube un _release_ por SSH, configura OpenClaw, construye y levanta el contenedor   |

**Modelo: Claude Haiku en Amazon Bedrock** (`us.anthropic.claude-haiku-5-5`, sin API key de terceros). Como una
instancia de Lightsail no puede tener rol de IAM, el stack crea un usuario IAM solo con permiso para invocar ese
modelo (`iam.yml`) y guarda su clave en Secrets Manager (`secrets-manager.yml`); `deploy-app` la lee y la
manda al servidor. OpenClaw usa `auth: aws-sdk` (las variables `AWS_*`) y el modelo se declara explícito en
`openclaw.json`, con el descubrimiento de Bedrock apagado, así que el usuario no necesita permisos de listado.

La **configuración como código** vive en `scripts/lightsail.sh`: `deploy` genera un lote de `openclaw config set`
(gateway en loopback, proveedor y modelo de Bedrock, carpeta de skills, política de Telegram) y lo aplica en un
contenedor de un solo uso antes de arrancar el gateway. El `openclaw.json` resultante vive en el volumen de datos.

Los **secretos que tú escribes no pasan por CloudFormation**: el user data y la plantilla son legibles; el token
de Telegram viaja solo en `app/.env` (0600) durante el despliegue. El token del gateway se genera una vez en la
instancia.

### Estructura

```text
openclaw-lightsail/
├── .devcontainer.json        # VS Code dev container
├── .docker/                  # dev container: Dockerfile, docker-compose.yml, initialize.sh, entrypoint.sh, aws.sh
├── .envs/                    # aws.env, sls.env, config.env (ignorados por git)
├── app/                      # lo que se despliega a Lightsail
│   ├── Dockerfile
│   ├── docker-compose.yml
│   ├── env.template          # variables que viajan al servidor
│   ├── env.sh                # env.template → .env (envsubst)
│   └── skills/               # skills de OpenClaw versionadas (se montan en /opt/skills)
├── serverless/infrastructure/
│   ├── serverless.yml, lightsail.yml, ssm.yml
│   ├── user-data.sh          # bootstrap de la instancia (Docker, swap, carpetas de datos)
│   ├── allowed-cidrs.js      # ALLOWED_SSH_CIDR → firewall (vacío = SSH abierto)
│   └── downloadSshKeyPair.sh # llave por defecto de Lightsail → ~/.ssh
├── scripts/lightsail.sh      # deploy, rollback, status, logs, chat, model, ssh, tunnel, token
├── docs/                     # esta guía + architecture.drawio (diagrama de arquitectura, draw.io)
├── .claude/                  # reglas, agente y skills de Claude Code para este repo
└── CLAUDE.md, changelog.md, cspell.json, ws.code-workspace, package.json
```

## Comandos npm

Todos se ejecutan dentro del dev container (orden de despliegue en el [README](../README.md#deployment)). Los de operación actúan sobre el stage cuyos archivos de
`.envs` cargó el contenedor (cada stage vive en su propia cuenta de AWS). Encuentran la
instancia por SSM con las credenciales de `.envs/aws.env`, así que no guardan IPs.

**Infraestructura** (Serverless Framework: `sls deploy|remove --stage <stage>` en `serverless/infrastructure`):

| Comando                                        | Qué hace                                                                                                                                                            |
| ---------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `npm run deploy-infra:dev` / `:test` / `:prod` | Crea o actualiza el stack: instancia Lightsail, IP estática, firewall, snapshot diario, usuario IAM de Bedrock y su secreto, parámetros SSM. Descarga la llave SSH. |
| `npm run remove-infra:dev` / `:test` / `:prod` | Borra el stack: la instancia, la IP, los datos de `/opt/openclaw/data` y los snapshots automáticos. Haz antes un snapshot manual si el estado importa.              |

**Agente** (`scripts/lightsail.sh`, por SSH):

| Comando                                      | Qué hace                                                                                                                                                                                                 |
| -------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `npm run deploy-app:dev` / `:test` / `:prod` | Genera `app/.env` y la configuración, sube un release nuevo de `app/`, construye la imagen, aplica la configuración (Bedrock, skills, Telegram) y levanta el `gateway`. Conserva los 3 últimos releases. |
| `npm run rollback`                           | Vuelve al release anterior y lo levanta.                                                                                                                                                                 |
| `npm run releases`                           | Lista los releases del servidor y cuál está activo (`current`).                                                                                                                                          |
| `npm run status`                             | Muestra el estado del contenedor y del gateway de OpenClaw.                                                                                                                                              |
| `npm run logs`                               | Sigue en vivo el log del gateway (Telegram, llamadas al modelo). `Ctrl+C` para salir.                                                                                                                    |
| `npm run chat`                               | Abre la interfaz de terminal (`openclaw tui`) dentro del contenedor.                                                                                                                                     |
| `npm run model`                              | Lista los modelos declarados. Con `npm run model -- <id>` fija el modelo por defecto entre los declarados (solo `BEDROCK_MODEL_ID`).                                                                     |
| `npm run ssh`                                | Abre una sesión SSH en la instancia como `ubuntu`.                                                                                                                                                       |
| `npm run tunnel`                             | Abre un túnel `localhost:18789` → Control UI del servidor (desde el dev container; reenvía el puerto en VS Code para usarlo en el Mac).                                                                  |
| `npm run token`                              | Imprime el token del gateway que pide la Control UI. Es estable entre releases (vive en `/opt/openclaw/gateway.token`).                                                                                  |
| `npm run ip-lightsail`                       | Imprime la IP pública de la instancia (de SSM).                                                                                                                                                          |
| `npm run key`                                | Descarga de nuevo la llave SSH de Lightsail de la región a `~/.ssh`.                                                                                                                                     |
| `npm run myip`                               | Imprime tu IP pública como `/32`, para ponerla en `ALLOWED_SSH_CIDR`.                                                                                                                                    |

**Calidad del repositorio:**

| Comando                | Qué hace                                                        |
| ---------------------- | --------------------------------------------------------------- |
| `npm run format`       | Formatea con prettier (yml, md, json) y reescribe los archivos. |
| `npm run format:check` | Comprueba el formato sin cambiar nada.                          |
| `npm run spell`        | Revisa la ortografía con cspell (inglés y español).             |

## Conectar la Control UI con el VPS

El gateway de OpenClaw (agente, Telegram y Control UI) escucha solo en `127.0.0.1:18789` de la instancia: ningún
puerto abierto a internet. La Control UI se abre por un túnel SSH y pide el **token del gateway**, que se genera
una vez y no cambia entre releases.

1. En el dev container, obtén la IP de la instancia:

   ```bash
   npm run ip-lightsail
   ```

2. En la **Terminal del Mac** (no en el dev container), abre el túnel y déjala abierta. La llave
   ya está en el Mac, en `~/.ssh-openclaw` (el dev container la monta desde ahí). Si tu región no
   es `us-east-1`, cambia el nombre del archivo:

   ```bash
   ssh -i ~/.ssh-openclaw/openclaw.lightsail.us-east-1.pem -N -L 18789:127.0.0.1:18789 ubuntu@<IP>
   ```

   No imprime nada: así debe quedar. `Ctrl+C` cierra el túnel.

3. Comprueba el túnel: <http://localhost:18789/healthz> debe responder.
4. En el dev container, obtén el token del gateway:

   ```bash
   npm run token
   ```

5. Abre <http://localhost:18789/>, entra a **Settings** y pega el token.

Alternativa sin la Terminal del Mac: `npm run tunnel` en el dev container y reenviar el puerto
`18789` en la pestaña _Ports_ de VS Code.

Si `localhost:18789` no carga: revisa que el túnel siga abierto, que `npm run status` muestre el contenedor
`openclaw` en `Up` y que el puerto 18789 del Mac no esté ocupado (`lsof -i :18789`). Si la página carga pero
rechaza la conexión, puede ser la comprobación de origen (`gateway.controlUi.allowedOrigins`, que `deploy`
fija a `localhost` y `127.0.0.1`).

> Sin verificar: todo lo anterior, incluido el nombre exacto del menú de la Control UI. Se tomó de la
> documentación de OpenClaw (<https://docs.openclaw.ai/install/docker>).
