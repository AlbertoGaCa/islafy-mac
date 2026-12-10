# Islafy para macOS

Port nativo para macOS de [Islafy](https://github.com/AlbertoGaCa/islafy), la Dynamic
Island para Spotify. Misma isla, mismos controles, mismas animaciones y mismas letras,
pero construida con Swift + AppKit y pensada para sentirse como una app de Mac.

**Repositorio:** [github.com/AlbertoGaCa/islafy-mac](https://github.com/AlbertoGaCa/islafy-mac) ·
**Original (Windows):** [github.com/AlbertoGaCa/islafy](https://github.com/AlbertoGaCa/islafy)

[![Islafy colapsada](docs/collapsed.png)](docs/collapsed.png)

| Expandida | Letras |
| --- | --- |
| [![Islafy expandida](docs/expanded.png)](docs/expanded.png) | [![Letras en la isla](docs/lyrics.png)](docs/lyrics.png) |

## Qué es

Una píldora flotante siempre visible en el centro superior de la pantalla. Muestra lo
que está sonando, permite controlarlo y, si quieres, muestra la letra sincronizada ahí
mismo. No usa Electron, Tauri ni WebView: dibuja la isla con Core Graphics y solo
repinta cuando algo cambia.

- **Ahora suena**: título, artista, álbum, carátula y estado desde la sesión de medios
  de macOS (Spotify, Música, navegadores, VLC… cualquier app que publique una sesión).
- **Controles**: play/pausa, anterior y siguiente.
- **Movible**: arrastra el fondo de la isla a cualquier posición y la recuerda al abrir.
  `⌃⌥I` la muestra u oculta, y **Centrar isla** está en el menú de la barra.
- **Ecualizador animado**: tres barras verdes mientras suena; icono de pausa cuando no.
- **Me gusta**: guarda o quita la canción actual de Tu biblioteca con el atajo nativo de
  Spotify (`⌥⇧B`).
- **Volumen por app**: controla el volumen de Spotify, no el volumen del sistema.
- **Clic en la portada**: activa Spotify y enciende su panel de letras.
- **Letras en la isla**: búsqueda en [LRCLIB](https://lrclib.net), líneas sincronizadas y
  la línea actual resaltada. Sin cuenta y sin API key.
- **Sin robar el foco**: panel no activante, invisible en el Dock y en ⌘Tab.
- **Menú de barra**: abrir, mostrar/ocultar, centrar, iniciar al iniciar sesión, permisos
  y salir. Una sola instancia.
- **Nativo y ligero**: un proceso de UI, sin runtime adicional. En reposo no consume CPU
  medible y el ecualizador solo repinta la isla a 12.5 fps.

La interfaz sigue en español, igual que la versión original. Una UI en inglés está en el
roadmap del proyecto original.

## Requisitos

- macOS 13 o posterior (probado en macOS 26.2, Apple Silicon).
- Spotify para las funciones específicas de Spotify (volumen, me gusta y abrir letras).
- Para compilar: Xcode Command Line Tools y Swift 5.9 o posterior. `cmake` solo es
  necesario si quieres reconstruir el adaptador de MediaRemote.

## Instalar

```bash
./build.sh
open dist/Islafy.app
```

O instálala en `~/Applications` y ábrela desde ahí:

```bash
make install
open ~/Applications/Islafy.app
```

También puedes arrastrar `dist/Islafy.app` a tu carpeta Aplicaciones. La app se queda en
la barra de menús; no aparece en el Dock. Para salir: icono de la barra → **Salir de
Islafy**.

> Mueve la app a su ubicación final **antes** de conceder permisos o activar el inicio
> automático. Si la mueves después, macOS puede volver a pedirte Automatización y
> Accesibilidad porque la ruta cambia.

El build local está firmado ad-hoc y no está notarizado. Si distribuyes el `.app` por
internet, macOS puede ponerle cuarentena; en ese caso ábrela con clic derecho → **Abrir**
(o usa una firma Developer ID + notarización para evitar el aviso).

### Permisos

La app funciona sin permisos para leer metadatos y controlar la reproducción. Solo dos
funciones necesitan permisos del sistema, y macOS los pide la primera vez que las usas:

| Permiso | Para qué | Cuándo se pide |
| --- | --- | --- |
| **Automatización** (controlar Spotify) | Leer y cambiar el volumen de Spotify | Al pasar el cursor por la isla por primera vez, o al mover el volumen |
| **Accesibilidad** | Enviar `⌥⇧B` (me gusta) y pulsar el botón de letras de Spotify | Al pulsar el corazón o la portada por primera vez |

Puedes revisarlos en **Ajustes del Sistema → Privacidad y seguridad → Automatización /
Accesibilidad**, o desde el menú de Islafy → **Permisos**. Si concedes Accesibilidad y el
botón sigue sin responder, cierra y vuelve a abrir Islafy.

> Si reconstruyes la app, la firma ad-hoc cambia y macOS puede pedirte los permisos otra
> vez. Es normal en builds de desarrollo.

### Desinstalar

Desactiva **Iniciar al iniciar sesión** desde el menú, sal de Islafy y borra
`~/Applications/Islafy.app` (o la carpeta donde la hayas puesto). Si quieres, quita los
permisos de Automatización y Accesibilidad en Ajustes del Sistema. El log de diagnóstico
está en `~/Library/Logs/Islafy/islafy.log`.

## Uso

1. Abre Islafy.
2. Pasa el cursor por la píldora para expandirla. Haz clic en el fondo para fijarla.
3. Arrastra el fondo de la píldora para moverla. La posición se guarda y se restaura al
   abrir. También puedes usar **Centrar isla** en el menú o `⌃⌥I` para ocultarla/mostrarla.
4. Pulsa **Letras** para ver la letra dentro de la isla.
5. Pulsa el **corazón** para guardar o quitar la canción actual.
6. Pulsa la **portada** para abrir Spotify con sus letras.
7. Arrastra el deslizador para cambiar el volumen de Spotify.
8. Clic derecho en el icono de la barra para el menú.

## Compilar

```bash
swift build -c release        # binario
./build.sh                    # app completa en dist/Islafy.app
make run                      # compilar y abrir
make test                     # pruebas del parser LRC y limpieza de títulos
make snapshots                # regenerar docs/*.png
```

El resultado es un binario nativo para la arquitectura de tu Mac. El adaptador de
MediaRemote incluido es universal (`arm64` + `x86_64`).

### Adaptador de MediaRemote

Desde macOS 15.4, Apple restringió el framework privado `MediaRemote` para apps de
terceros. Islafy usa [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter),
que ejecuta un helper dentro de `/usr/bin/perl` (binario firmado por Apple) para seguir
leyendo la sesión de medios y controlando la reproducción. El framework ya está incluido
en `ThirdParty/mediaremote-adapter/prebuilt`; si quieres reconstruirlo:

```bash
./Scripts/build-adapter.sh
```

La app arranca un proceso `perl` de larga vida que emite actualizaciones en JSON. Es
event-driven: en reposo no hace polling y no consume CPU apreciable. La carátula se pide
una vez por canción.

## Cómo funciona

- **UI**: Swift + AppKit. Una `NSPanel` no activante, transparente, a nivel de barra de
  estado, con un `NSView` que dibuja la isla con Core Graphics.
- **Layout y animación**: los mismos valores de la versión de Windows (250×38 colapsada,
  430×178 expandida, 470×196 con letras, radio 28, tiempos de hover 110/300 ms,
  interpolación exponencial 0.26 por frame y ease-out cúbico).
- **Medios**: el adaptador escucha la sesión del sistema y emite título, artista, álbum,
  duración, posición, estado, comandos soportados y app de origen. La carátula se obtiene
  con una consulta aparte y se cachea.
- **Letras**: LRCLIB (`/api/get` y `/api/search`), parser LRC con múltiples timestamps,
  fallback a letra plana y limpieza de títulos (`feat`, `remaster`, `live`, etc.).
- **Volumen**: AppleScript (`sound volume`) sobre Spotify; se aplica con coalescencia para
  no saturar la cola mientras arrastras.
- **Me gusta**: activa Spotify y envía `⌥⇧B` con `CGEvent`.
- **Letras de Spotify**: UI Automation busca el botón de letras en el árbol de
  accesibilidad de Spotify y lo pulsa si está apagado.
- **Posición**: al arrastrar el fondo se guarda un offset en `UserDefaults` y se restaura
  al abrir; el atajo global `⌃⌥I` usa Carbon y no necesita permisos.
- **Notificaciones**: toasts debajo de la isla, con la misma duración que el original.

## Rendimiento

Medido en un MacBook Air M1 (8 GB, macOS 26.2), build `release`, Spotify pausado:

| Estado | RAM (app) | CPU |
| --- | --- | --- |
| En reposo / pausado | ~54 MB | 0.0% |
| Reproduciendo, isla colapsada | ~54 MB | <1% de un núcleo |
| Isla expandida | ~54 MB | 0.0% |
| Letras abiertas | ~54 MB | 0.0% (solo repinta al cambiar de línea) |

El helper de MediaRemote añade unos 23 MB en su propio proceso (`/usr/bin/perl`), por lo
que el total ronda los 77 MB. Buena parte de la RAM de la app es el runtime de
AppKit/Swift, no la isla. La app no usa GPU para dibujar y no repinta si no hay cambios
visibles.

## Limitaciones

- macOS 13+; pensada para la pantalla principal (igual que la versión de Windows).
- Las acciones de Spotify (volumen, me gusta, abrir letras de Spotify) apuntan a Spotify.
  La sesión de otras apps se muestra y se controla, pero el punto verde y esas acciones
  siguen siendo de Spotify.
- El botón de letras de Spotify depende del árbol de accesibilidad y del idioma de su UI.
  Las letras dentro de la isla siguen funcionando aunque ese botón falle.
- No hay barra de progreso ni seek todavía (está en el roadmap del original).
- UI en español; sin localización a inglés todavía.
- Usa un framework privado de macOS a través del adaptador. Una futura actualización de
  macOS podría romperlo, igual que pasó con la versión directa en 15.4.
- La firma es ad-hoc: para distribución pública conviene Developer ID + notarización.

## Privacidad

- Sin telemetría, cuentas ni API keys.
- La lectura de medios y el volumen son locales (MediaRemote y AppleScript).
- Las letras se piden a LRCLIB con título, artista, álbum y duración.
- No se graba audio ni se captura la pantalla.

## Créditos y licencias

- Proyecto original: [Islafy](https://github.com/AlbertoGaCa/islafy) de Alberto GaCa, MIT.
- [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter) de Jonas van den
  Berg y contribuidores, BSD 3-Clause. Texto completo en
  [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) y en
  `ThirdParty/mediaremote-adapter/LICENSE`.
- Letras: [LRCLIB](https://lrclib.net).
- Islafy no está afiliada a Spotify AB.

El código de este port está bajo la licencia MIT incluida en [`LICENSE`](LICENSE).

---

## English

A native macOS port of Islafy, the Spotify Dynamic Island. Same island, controls,
animations and lyrics, rebuilt with Swift + AppKit.

- Now playing from any app that publishes a macOS media session, with a green dot for
  Spotify.
- Play/pause, previous/next, animated equalizer, Spotify like (`⌥⇧B`), per-app Spotify
  volume, and click-the-cover to open Spotify with its lyrics panel.
- Synced lyrics inside the island via LRCLIB, no account or API key.
- Draggable island with remembered position; `⌃⌥I` shows/hides it and the menu can
  center it.
- Non-activating floating panel, menu bar item, launch at login, single instance.
- Native drawing with Core Graphics; no WebView, no Electron.

Build with `./build.sh`, then open `dist/Islafy.app`. Requires macOS 13+ and Xcode
Command Line Tools. Spotify is required for its specific actions. macOS will ask for
Automation (Spotify volume) and Accessibility (like / Spotify lyrics button) the first
time those features are used. No screen recording or other permissions are needed.

The app bundles [MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter)
(BSD-3-Clause) to read the now-playing session through macOS's signed `/usr/bin/perl`,
because MediaRemote has been restricted for third-party apps since macOS 15.4.

MIT licensed. Not affiliated with Spotify AB.
