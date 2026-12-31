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

Al entrar aparecés en el lobby, una plataforma con un portal por modo de juego. En el Clásico, saltás entre torres cargando el salto: cuanto más tiempo mantenés apretado, más lejos llegás, pero no ves dónde vas a caer. Si errás, caés entre las nubes y volvés a empezar. El plan completo está en [`docs/PLAN.md`](docs/PLAN.md).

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
4. Probá con **Play** en Studio. Deberías ver en la consola `[Server] Juego iniciado` y `[Client] Hola, ...!`, y tu nombre arriba a la derecha con las columnas *Puntos* y *Récord*.

Para probar con varios jugadores: en la barra de arriba de Studio, abrí el menú de modos de prueba, elegí **Server & Clients** con **2** clientes y apretá Play (o `F7`). Se abre una ventana por jugador y otra del servidor. Para terminar, tocá **End Session** en cualquiera de ellas. La ventana que no está al frente corre a pocos FPS (unos 15), así que el otro jugador se ve entrecortado; mejora subiendo *Maximum Frame Rate* en el menú del juego (Esc → Settings) de las dos ventanas.

Para probar la Carrera solo: en Studio, seleccioná `Workspace` y agregale un atributo booleano `DebugRace` en `true`. Así larga con un solo anotado.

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

## Récords guardados

Los récords y el cartel del lobby usan los DataStores de Roblox, que solo funcionan con el juego publicado (puede ser privado). Para probarlos en Studio:

1. **File → Publish to Roblox**.
2. **Game Settings → Security → Enable Studio Access to API Services**, y guardá.
3. Probá con **Play** normal: los jugadores de prueba de *Server & Clients* no se guardan.

Lo jugado en Studio se guarda aparte y no aparece en el ranking real. El cartel se actualiza cada minuto.

## Sonidos

Los sonidos del juego están en `assets/sounds` (marimba: `bonus_2` a `bonus_5` para los saltos múltiples y `land` para cada punto normal). Roblox necesita que estén subidos a tu cuenta:

1. En Studio: **Window → Asset Manager → Bulk Import** y elegí los 5 archivos `.ogg`.
2. Click derecho en cada audio → **Copy Asset ID**.
3. Pegalos en `src/shared/Config.luau`, en `BonusSoundIds`, con el formato `"rbxassetid://123456789"`.

## Nubes (niebla)

El mar de niebla lo arma `src/client/CloudController.luau` con dos texturas hechas en Blender, que están en `assets/textures/clouds`:

- `niebla_bocanadas.png`: cuatro bocanadas (2x2) para las partículas.
- `niebla_capa.png`: la textura de las capas. Se repite sin que se note la unión.
- `niebla.blend`: la escena de Blender con el volumen del que salen las bocanadas.

Si las cambiás, subilas de nuevo a Roblox y pegá los IDs: el de las capas en `src/client/FogLayer.model.json` (va dos veces) y el de las bocanadas en `PUFF_TEXTURE`, en `CloudController.luau`.

La niebla nunca tapa las próximas torres: `CloudTop`, `CloudClearance` y `CloudLookAhead`, en `src/shared/Config.luau`, fijan cuánto puede subir y cuánto espacio libre deja. Si en el celular anda lento, bajá `CloudParticleRate`.

Los modelos de `assets/models/clouds` son las nubes anteriores: ya no se usan.
