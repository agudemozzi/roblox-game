# Roblox Game

Proyecto base de un juego de Roblox, manejado con [Rojo](https://rojo.space) para que el código viva en este repositorio y se sincronice con Roblox Studio.

## Estructura

```
src/
  server/   -> ServerScriptService.Server       (lógica del servidor)
  client/   -> StarterPlayerScripts.Client      (lógica de cada jugador)
  shared/   -> ReplicatedStorage.Shared         (módulos que usan ambos)
default.project.json   cómo se mapean las carpetas dentro de Studio
rokit.toml             versiones de Rojo, Selene y StyLua
```

Convención de nombres de Rojo:

- `Algo.server.luau` → `Script` (corre en el servidor)
- `Algo.client.luau` → `LocalScript` (corre en el cliente)
- `Algo.luau` → `ModuleScript` (se usa con `require`)

## El juego

Saltás entre torres cargando el salto: cuanto más tiempo mantenés apretado, más lejos llegás, pero no ves dónde vas a caer. Si errás, caés entre las nubes y volvés a empezar. El plan completo está en [`docs/PLAN.md`](docs/PLAN.md).

| | PC | Celular |
|---|---|---|
| Caminar | WASD | Joystick de la izquierda |
| Cargar y saltar | Mantener **Espacio** y soltar | Mantener el botón **SALTAR** y soltar |
| Apuntar | Caminar hacia donde querés saltar. Mientras cargás, **A/D** giran al personaje en el lugar para afinar. | Caminar con el joystick; mientras cargás, izquierda/derecha giran al personaje. |
| Corregir en el aire | WASD | Joystick |

El personaje se agacha cuanto más cargás y tiembla al llegar al máximo. Solo se puede cargar quieto y en el piso. Con carga casi máxima, al aterrizar el personaje trastabilla unos studs hacia adelante.

## Primera vez (una sola vez por PC)

1. Instalá **Git**, **VS Code** y **Roblox Studio**.
2. Instalá **Rokit**: descargá el instalador de Windows desde <https://github.com/rojo-rbx/rokit/releases> y corré `rokit self-install` en una terminal nueva.
3. Cloná el repo y entrá a la carpeta:
   ```
   git clone https://github.com/agudemozzi/roblox-game.git
   cd roblox-game
   ```
4. Instalá las herramientas del proyecto:
   ```
   rokit install
   ```
5. Instalá el plugin de Rojo en Studio:
   ```
   rojo plugin install
   ```
6. Abrí la carpeta en VS Code y aceptá instalar las extensiones recomendadas (Rojo, Luau LSP, StyLua, Selene).

## Trabajar día a día

1. En la carpeta del proyecto corré:
   ```
   rojo serve
   ```
   (o desde VS Code: paleta de comandos → *Rojo: Open menu* → *Start server*).
2. En Roblox Studio abrí un *Baseplate* nuevo, andá a la pestaña **Plugins → Rojo** y tocá **Connect**.
3. Editá los archivos en VS Code; los cambios aparecen en Studio al instante.
4. Probá con **Play** en Studio. Deberías ver en la consola `[Server] Juego iniciado` y `[Client] Hola, ...!`, y las monedas (*Coins*) subiendo arriba a la derecha.

> Ojo: Rojo pisa lo que esté en las carpetas que maneja (`Shared`, `Server`, `Client`). Los mapas, modelos y partes que armes a mano en Studio guardalos en el archivo del lugar (o publicalo en Roblox); no se pierden.

## Herramientas de calidad

```
stylua src     # da formato al código
selene src     # busca errores comunes
```

## Generar un archivo del juego

```
rojo build -o game.rbxl
```

## Sonidos

Los sonidos del juego están en `assets/sounds` (marimba: `bonus_2` a `bonus_5` para los saltos múltiples y `land` para cada punto normal). Roblox necesita que estén subidos a tu cuenta:

1. En Studio: **Window → Asset Manager → Bulk Import** y elegí los 5 archivos `.ogg`.
2. Click derecho en cada audio → **Copy Asset ID**.
3. Pegalos en `src/shared/Config.luau`, en `BonusSoundIds` y `LandSoundId`, con el formato `"rbxassetid://123456789"`.

## Nubes

Las nubes se arman con los modelos que haya en `assets/models/clouds` (Rojo los carga en `ReplicatedStorage.CloudAssets`). Si la carpeta está vacía, se usan cúmulos de esferas.

Para agregar modelos: en Studio, Toolbox → buscá "cloud" → insertá la nube en Workspace, revisá en el Explorador que **no tenga scripts adentro**, clic derecho → **Save to File** → guardala como `.rbxm` en `assets/models/clouds/` (desde Windows: `\\wsl.localhost\Ubuntu\home\agudemozzi\Projects\roblox-game\assets\models\clouds`). Después borrala del Workspace. El juego las clona con tamaño y rotación al azar.
