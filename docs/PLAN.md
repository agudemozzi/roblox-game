# Plan del juego: saltos entre torres

> Documento para implementar por fases. Cada fase termina con criterios de aceptación que Agustín prueba en Studio antes de seguir con la siguiente.

## 1. La idea en una frase

El jugador está parado sobre una torre. **Mantiene apretado Espacio** para cargar un salto. Cuanto más lo mantiene, más lejos llega, pero no ve dónde va a caer. Si llega a la torre siguiente, suma un punto. Si no llega, cae a la lava, pierde y vuelve a empezar desde la primera torre. Las torres varían en distancia, altura y tamaño, y el juego se va haciendo más difícil.

## 2. Reglas del juego

| Regla | Decisión |
|---|---|
| Movimiento en la torre | **Se puede caminar** sobre la tapa de la torre (WASD o joystick), a una velocidad reducida (`WalkSpeed` de 12) para poder ajustar la posición con precisión. Si te caés del borde caminando, perdés. |
| Dirección del salto | **La elige el jugador.** El salto sale hacia donde mira el personaje, que gira al caminar. Mientras carga, el input hacia los costados lo gira en el lugar para afinar la puntería (ver Fase 1b). |
| Carga | Arranca al apretar Espacio (en el celular, un botón en pantalla, y en el joystick, el botón A). Llega al máximo en `ChargeTime` segundos y ahí se queda fija. Se suelta el botón y salta. |
| Cuándo se puede cargar | Solo con el personaje en el piso y quieto (velocidad horizontal menor a `ChargeMaxSpeed`). Si se aprieta en el aire o caminando, no pasa nada. **Mientras carga no puede caminar**, solo girar. |
| Control en el aire | **Sí hay.** Durante el vuelo, WASD o el joystick empujan un poco al personaje hacia adelante, atrás o a los costados (según la cámara). Sirve para corregir un salto mal calculado, pero no para salvar uno muy errado: el cambio de velocidad total por salto tiene un tope (`AirControlMaxDelta`). |
| Pista visual | El personaje se agacha más cuanto más carga y tiembla cuando llega al máximo. También hay un sonido que va subiendo de tono. No hay barra ni línea de trayectoria. |
| Aterrizaje normal | Al tocar la parte de arriba de una torre se frena el movimiento horizontal, para que el personaje no se resbale del borde. Desde ahí puede caminar para acomodarse. |
| Aterrizaje con carga máxima (trastabilleo) | Si el salto salió con carga ≥ `StumbleThreshold` (0,95), al aterrizar el personaje **trastabilla**: sigue deslizándose `StumbleDistance` (unos 2,5 studs) hacia donde venía, durante `StumbleDuration` (0,35 s), sin poder controlarlo y con una animación de tropiezo. Si cayó cerca del borde, puede irse a la lava. Así, ir a fondo tiene un riesgo. |
| Puntaje | Es el número de la torre más lejana a la que llegó en esa partida. Saltarse una torre está permitido, si alguien llega. |
| Muerte | Caer por debajo del nivel de la lava (o tocarla). Muestra el puntaje y, al rato, vuelve a la torre 0. |
| Reinicio | Rápido, en 1,5 segundos, sin pantalla de carga. En este tipo de juego el "una más" depende de que reiniciar sea instantáneo. |
| Multijugador | Todos los jugadores del servidor comparten el **mismo recorrido**, pero no chocan entre sí. Así se ven unos a otros saltando y cayendo, que es parte de lo divertido. |

## 3. Física del salto

Se aplica una velocidad inicial al `HumanoidRootPart` en la dirección a la que mira el personaje (la que eligió con la cámara mientras cargaba), con un **ángulo fijo**:

```
carga     c ∈ [0, 1]   (lineal según el tiempo apretado; probar también c² para tener más control en saltos cortos)
velocidad v = lerp(MinLaunchSpeed, MaxLaunchSpeed, c)
vector    = mirada_horizontal * v*cos(θ) + Vector3.yAxis * v*sin(θ)
```

Valores iniciales en `Config.luau` (se ajustan probando):

| Config | Valor | Nota |
|---|---|---|
| `ChargeTime` | 1.0 s | |
| `MinLaunchSpeed` | 35 | alcance en plano de unos 6 studs |
| `MaxLaunchSpeed` | 110 | alcance en plano de unos 62 studs |
| `LaunchAngle` | 45° | |
| Gravedad | la de Roblox (196,2) | no se toca |
| `WalkSpeed` | 12 | sobre la torre (el default de Roblox es 16) |
| `ChargeMaxSpeed` | 1 stud/s | por encima de esto no se puede empezar a cargar |
| `AirControlAccel` | 30 studs/s² | cuánto empuja el input en el aire |
| `AirControlMaxDelta` | 10 studs/s | tope del cambio total de velocidad horizontal por salto |
| `StumbleThreshold` | 0.95 | carga mínima para trastabillar |
| `StumbleDistance` | 2.5 studs | |
| `StumbleDuration` | 0.35 s | |

**Alcance teórico** (lo usa el generador para que toda torre se pueda alcanzar), con desnivel `Δh` (positivo si la torre de destino está más alta):

```
vy = v*sin(θ),  vx = v*cos(θ)
disc = vy² − 2·g·Δh        (si es < 0, no se llega a esa altura)
t = (vy + sqrt(disc)) / g
alcance = vx · t
```

Con v=110: Δh −15 → 74 studs, Δh 0 → 62, Δh +8 → 52, Δh +15 → 36.

### Cómo se controla al personaje (punto de riesgo)

El `Humanoid` de Roblox tiene su propio control en el aire: si el jugador aprieta una tecla en pleno vuelo, intenta llevar la velocidad horizontal a `WalkSpeed` (12), lo que **frenaría en seco** un salto que va a 70 studs/s. Por eso el control en el aire se hace a mano:

1. En el piso, el movimiento es el normal del Humanoid (con `WalkSpeed = 12`). Mientras carga, `WalkSpeed = 0` y el personaje gira para mirar hacia la cámara.
2. El salto nativo se desactiva con `Humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)` y `JumpPower = 0`. Espacio (y ButtonA) se capturan con `ContextActionService:BindActionAtPriority` a prioridad alta, devolviendo `Sink` para que no lleguen al control por defecto. En el celular se oculta el botón de salto nativo y se pone uno propio.
3. Al soltar: `HumanoidRootPart.AssemblyLinearVelocity = vector` y `Humanoid:ChangeState(Enum.HumanoidStateType.Freefall)`.
4. **Durante el vuelo**, para que el Humanoid no interfiera: `Humanoid.WalkSpeed = 0` (o `PlatformStand = true` si con eso no alcanza). En cada `RenderStepped` se lee el input con `ControlModule:GetMoveVector()`, se lo pasa a coordenadas de la cámara (solo horizontal) y se suma `input * AirControlAccel * dt` a la velocidad, acumulando hasta `AirControlMaxDelta` en total.
5. Al aterrizar (`Humanoid.FloorMaterial ~= Air` o un raycast corto hacia abajo): si no trastabilla, se pone la velocidad horizontal en cero. Si trastabilla, durante `StumbleDuration` se fuerza una velocidad horizontal de `StumbleDistance / StumbleDuration` en la dirección del vuelo y después se frena. Recién ahí se devuelve `WalkSpeed = 12`.
6. **Verificarlo en la Fase 1:** sin input en el aire, la distancia real tiene que coincidir con la fórmula con un error menor al 10%. Con input, el desvío máximo tiene que rondar lo esperado por `AirControlMaxDelta` (unos ±8 studs en un salto largo). Si el Humanoid igual frena el vuelo, pasar al plan B: `PlatformStand = true` en el aire y enderezar al personaje al aterrizar.

El personaje es propiedad del cliente en la red, así que **el salto se calcula y se aplica en el cliente**. El servidor solo valida dónde aterriza y si murió (ver sección 6).

## 4. Generación de torres

- El recorrido es **infinito** y lo genera el **servidor** en `workspace.Course`, con un `Random` que usa una semilla fija por servidor.
- Cada torre es una ruina de piedra con tapa redondeada (polígono de 8, 10 o 12 lados, área = lado²; `shared/TowerShapes.luau`). La tapa se llama `Tower<n>` y lleva los atributos `Index`, `TopY`, `Side`, `Sides` y `Yaw`. Los modelos están en `assets/models/towers` (se generan con `kit_ruinas.py` en Blender) y en el juego quedan en `ServerStorage.TowerAssets`.
- Siempre hay al menos `TowersAhead = 15` torres generadas por delante del jugador que más avanzó. Las que quedan muy atrás de todos se borran, para no acumular partes.
- La torre 0 es grande (12×12) y sirve de punto de inicio.
- Las distancias se miden de centro a centro. Como el jugador puede caminar sobre la tapa para acercarse o alejarse, la distancia real del salto la termina de decidir él.

### Dificultad según el número de torre `n`

`d = clamp(n / 100, 0, 1)` es el progreso de dificultad, que llega al máximo en la torre 100, al entrar al espacio.

| Parámetro | Fácil (d=0) | Difícil (d=1) |
|---|---|---|
| Distancia horizontal entre centros | 14–22 studs | 22–48 studs |
| Desnivel respecto de la anterior | ±2 | −12 a +10 |
| Lado de la tapa (raíz de su área) | 10 | 6 |
| Giro de dirección respecto de la anterior | ±15° | ±60° |

**Para que no frustre:** la tapa suma hasta `LongJumpExtraSide` (1,5) studs cuando el salto es largo, y una de cada `RestEvery` (10) torres es de descanso y suma `RestExtraSide` (2). Nunca pasa de 10 ni baja de 6. Antes el mínimo era 4 y se llegaba al máximo en la torre 60: se achicaba todo demasiado rápido.

**Garantía de que se puede llegar:** después de sortear la distancia y el desnivel, si la distancia supera el 85% del alcance máximo para ese `Δh` (sin contar el control en el aire), se achica hasta ese 85%. Además, cuando la carga máxima hace falta para llegar, la tapa de destino tiene que ser al menos de `StumbleDistance + 2` studs de lado, para que el trastabilleo no sea una muerte segura. Además, la altura absoluta se mantiene entre `MinTowerTop` y `MaxTowerTop`, para que nada quede bajo la lava ni demasiado alto.

El generador es un **módulo puro** en `shared/`: recibe `(rng, index, previousTower)` y devuelve los datos de la torre (posición y tamaño), sin crear partes. Así se puede probar de forma aislada y más adelante permite tener un "desafío diario" con la misma semilla para todos.

## 5. Arquitectura de código

```
src/
  shared/
    Config.luau           todos los números del juego (ya existe, se extiende)
    JumpPhysics.luau      chargeToVelocity(c, lookVector), maxRange(v, dh): funciones puras
    TowerGenerator.luau   nextTower(rng, index, prev) -> {position, size, yaw}: función pura
    Remotes.luau          crea (servidor) u obtiene (cliente) los RemoteEvents
  server/
    Main.server.luau      arranca los servicios en orden
    CourseService.luau    crea y borra las torres en workspace.Course y expone getTower(index)
    RunService.luau       estado de cada jugador: torre actual, puntaje, récord; aterrizajes y muertes
    DataService.luau      guarda y carga el récord y las monedas (DataStore)   [Fase 3]
    LeaderboardService.luau  tabla global de récords (OrderedDataStore)   [Fase 3]
  client/
    Main.client.luau      arranca los controladores
    JumpController.luau   input, carga, apuntar con la cámara, aplicar velocidad, control en el aire, aterrizaje y trastabilleo
    HudController.luau    barra de carga, puntaje actual, récord, pantalla de "perdiste"
```

> Nota: el ejemplo actual (monedas pasivas cada 10 s en `Main.server.luau`) **se borra** en la Fase 1. Las monedas vuelven en la Fase 5 como premio por torre.

Para evitar choques de nombres con servicios de Roblox, `RunService.luau` puede llamarse `RunTracker.luau`. Queda a criterio de quien lo implemente.

### Remotes

| Nombre | Dirección | Datos |
|---|---|---|
| `Landed` | cliente → servidor | `towerIndex: number` |
| `RunUpdate` | servidor → cliente | `{ score, best }` |
| `RunEnded` | servidor → cliente | `{ score, best, isNewBest }` |

## 6. Validación en el servidor (antitrampa básica)

- **Aterrizaje:** cuando llega `Landed(i)`, el servidor verifica que `i > torreActual`, que `i ≤ torreActual + 2` y que el `HumanoidRootPart` esté dentro del rectángulo de la tapa de la torre `i` (con 1 stud de margen), a no más de 6 studs de altura sobre la tapa. Si algo no cuadra, lo ignora.
- **Muerte:** en cada `Heartbeat` (o cada 0,1 s), si la Y del `HumanoidRootPart` queda por debajo de `LavaY`, el servidor termina la partida. No se confía en el cliente para esto.
- **Reinicio:** el servidor hace `character:PivotTo(spawn de la torre 0)`, pone la velocidad en cero y resetea la torre actual a 0.

## 7. Fases

Cada fase es un PR aparte. Antes de abrirlo, correr `stylua src`, `selene src` y `rojo build -o /tmp/test.rbxl`, y que no den errores.

### Fase 1: El salto cargado (prototipo)

- Extender `Config.luau` con los valores de la sección 3.
- `JumpPhysics.luau` y `JumpController.luau`: `WalkSpeed` reducido, salto nativo desactivado, carga con Espacio, ButtonA o un botón táctil (solo quieto y en el piso), apuntar con la cámara mientras carga, aplicar la velocidad, control en el aire con tope, y aterrizaje con y sin trastabilleo.
- Una barra de carga mínima en `HudController.luau`.
- Unas 5 torres fijas de prueba, creadas por código en el servidor a distancias conocidas (15, 25, 35, 45 y 55 studs) y un piso de "lava" que por ahora solo te devuelve a la torre 0.
- Borrar el ejemplo de monedas pasivas.

**Aceptación:**
- Se puede caminar despacio sobre la torre y el salto normal de Roblox no funciona.
- Caminando o en el aire, Espacio no hace nada. Quieto, carga la barra; mientras carga, no camina y gira siguiendo la cámara. Al soltar, salta hacia donde mira.
- Con carga mínima no se llega a la torre de 15 y con la máxima se llega a la de 55.
- Sin tocar nada en el aire, la distancia real coincide con `maxRange` con un error menor al 10% (dejar un `print` de debug con la distancia medida).
- Con WASD en el aire se corrige un poco la trayectoria en las 4 direcciones, sin frenar el salto en seco y sin poder "volar".
- Con carga máxima, al aterrizar el personaje se desliza unos 2–3 studs hacia adelante con animación de tropiezo; con carga menor, se queda donde cayó.

### Fase 1b: Ajustes después de la primera prueba

Resultado de la prueba de la Fase 1: la física coincide con la fórmula (60,9 studs reales contra 62,1 esperados con carga máxima, un 2% de error). El control en el aire funciona como se buscaba: desplaza sin rotar al personaje y no hay que cambiarlo.

**1. El salto sale hacia donde mira el personaje, no la cámara**
- Se saca el giro automático hacia la cámara mientras se carga.
- Para apuntar, el personaje camina: con `AutoRotate` gira solo hacia donde se mueve.
- **Ajuste fino mientras carga:** el input horizontal (A/D, o el joystick hacia los costados) **gira al personaje en el lugar**, a `ChargeTurnSpeed` (90°/s), sin moverlo. Así se puede corregir la puntería sin dejar de cargar, también en el celular. Adelante y atrás no hacen nada mientras se carga.

**2. Agacharse como pista principal de la carga (en vez de la barra)**
- Mientras carga, el personaje **se va agachando** en proporción a la carga: a más carga, más abajo. Con carga máxima llega a la posición más baja y **tiembla levemente**, para avisar que está a fondo (y que va a trastabillar).
- Al soltar, el cuerpo se estira de golpe (unas décimas de segundo) mientras sale el salto.
- **Cómo se hace, sin assets:** pose procedural en avatares R15. En cada `Stepped`, después del Animator, se modifican los `Motor6D.Transform`: el `Root` baja (`CrouchDepthRatio` = 40% del largo de la pierna a carga máxima), y `LeftHip`/`RightHip`, `LeftKnee`/`RightKnee` y `LeftAnkle`/`RightAnkle` se doblan para que los pies queden en el piso. El torso se inclina un poco hacia adelante.
- **Que lo vean los demás jugadores:** los cambios a `Motor6D.Transform` no se replican. El cliente avisa al servidor con un remote `ChargeState(isCharging)`; el servidor guarda el atributo `ChargeStartedAt` en el personaje y cada cliente dibuja el agachado de los otros jugadores calculando la carga a partir de ese atributo.
- **Avatares R6:** el juego se configura para usar solo R15 (Game Settings → Avatar → R15). Esa opción se cambia en Studio, no desde el código, y la tiene que tocar Agustín una vez.
- **La barra:** se saca. Queda el sonido que sube de tono (Fase 4) como segunda pista.

**3. Carga máxima siempre igual**
Es el comportamiento esperado: la física es determinista y cargar a fondo siempre llega a unos 62 studs en plano. En las torres de prueba eso alcanza para ir y volver entre la primera y la última, pero en el recorrido real de la Fase 2 cada torre está a otra distancia y a otra altura, así que la carga máxima va a pasarse de largo casi siempre. Además, a fondo se trastabilla. No se cambia nada.

**Aceptación de la Fase 1b:**
- Si el personaje mira a la derecha y la cámara hacia adelante, salta hacia la derecha.
- Mientras carga, A/D (o el joystick) lo giran en el lugar, sin moverlo.
- Al cargar se va agachando de forma continua y a carga máxima tiembla. Al soltar se estira.
- No aparece la barra.
- Con 2 jugadores (Test → 2 Players), cada uno ve al otro agacharse.

### Fase 2: Recorrido infinito, muerte y puntaje

**Generación (`shared/TowerGenerator.luau`, función pura)**
- `nextTower(rng: Random, index: number, prev: TowerData): TowerData`, donde `TowerData = { index, center: Vector3 (centro de la tapa), side: number, heading: number }`.
- `heading` es la dirección acumulada del recorrido. Cada torre la gira un ángulo al azar dentro de ±giro(d), así el recorrido zigzaguea y el jugador tiene que apuntar.
- La distancia de centro a centro sale de la tabla de la sección 4, con dos límites:
  - **Mínima:** `prev.side/2 + side/2 + MinEdgeGap` (4 studs), para que las torres nunca se toquen y siempre haya que saltar.
  - **Máxima:** el 85% de `maxRange(MaxLaunchSpeed, Δh)`, para que se pueda llegar siempre.
- Si para llegar hace falta más del 80% del alcance máximo, la tapa mide al menos `StumbleDistance + 2`, para que el trastabilleo no sea una muerte segura.
- La altura queda entre `MinTowerTop` (15) y `MaxTowerTop` (60), siempre arriba de la lava.

**Recorrido (`server/CourseService.luau`)**
- Semilla al azar por servidor, con `Random.new(seed)`. Las torres se generan en orden, así el recorrido es el mismo para todos.
- `ensureAhead(maxIndex)` mantiene `TowersAhead` (15) torres por delante del jugador que más avanzó. `prune(minIndex)` borra las que quedan más de 5 torres atrás del jugador más atrasado, pero la torre 0 no se borra nunca.
- `getTower(index): TowerData?` lo usa la validación.
- Se borran las torres de prueba de la Fase 1 y su config.
- **Chequeo automático en Studio:** al arrancar, si `RunService:IsStudio()`, se generan 500 torres en memoria (sin crear partes) y se verifica que cada una se pueda alcanzar. El resultado sale en la salida como `[Course] 500 torres verificadas` o como un error con la torre problemática.

**Partida (`server/RunTracker.luau`)**
- El estado de cada jugador es `{ current, best }`, y el récord es solo de la sesión (se guarda en la Fase 3).
- Remote `Landed(index)` con la validación de la sección 6. Si es válido: `current = index`, se actualiza `best` y se manda `RunUpdate`.
- Al morir (`Humanoid.Died`, por la lava o por caerse caminando): `RunEnded { score, best, isNewBest }`, y la partida vuelve a 0. El personaje reaparece en la torre 0 a los `RespawnTime` segundos, como ahora.

**Cliente**
- `JumpController`: al terminar un aterrizaje (o el trastabilleo), hace un raycast corto hacia abajo contra `workspace.Course`. Si toca una tapa con atributo `Index`, manda `Landed(index)`.
- **Torre siguiente resaltada:** la tapa de la torre `current + 1` brilla suave (un `Highlight` o un color más claro), solo para el jugador local. Así se entiende a dónde ir, sobre todo en el celular.
- `HudController` nuevo (sin barra de carga): el puntaje grande arriba al centro, el récord chico debajo y, al morir, un cartel "Perdiste: N torres" ("¡Nuevo récord!" si corresponde) durante el tiempo de reaparición. Todo con tamaños en `Scale` y `DeviceSafeInsets`.

**Varios**
- Jugadores sin colisión entre sí (CollisionGroup `Players`, asignado en `CharacterAdded`).

**Aceptación:**
- Se juega sin fin. Las primeras 10 torres son fáciles y alrededor de la 40 ya cuesta.
- En la salida aparece `[Course] 500 torres verificadas`, sin errores.
- El puntaje sube al aterrizar en una torre nueva y no sube si volvés a la misma.
- Caer a la lava o caerse caminando muestra el cartel y te devuelve a la torre 0 con el puntaje en 0. El récord de la sesión se mantiene.
- La torre siguiente se distingue bien en PC y en el emulador de celular.
- Con 2 jugadores (Test → 2 Players), cada uno tiene su puntaje, no chocan y las torres se siguen generando para el que va adelante.

### Fase 2b: Ajustes después de probar la Fase 2

**1. Arreglo: el puntaje no subía**
- **Causa:** el cliente avisa `Landed(i)` en el mismo instante en que aterriza, pero la posición del personaje le llega al servidor con unas décimas de retraso. En ese momento el servidor todavía lo ve en el aire (a 70 studs/s, unos 7 studs antes de la torre), así que la validación lo rechazaba siempre. Por eso el resaltado tampoco pasaba de la primera torre.
- **Arreglo:** el servidor no valida una sola vez. Cuando llega `Landed(i)`, revisa la posición cada 0,1 s durante hasta 1,5 s y acepta apenas el personaje está sobre la tapa. Si en ese tiempo nunca coincide, lo descarta. Se agrega un log `[Run]` con el motivo de cada rechazo para diagnosticar.

**2. Puntos con bonus por saltar varias torres de una**
- Se separan dos cosas: la **torre actual** (dónde estás) y los **puntos** (lo que se muestra y se guarda como récord).
- Si en un salto avanzás `n` torres, sumás **n² puntos**: 1 torre = 1, 2 torres = 4, 3 torres = 9, 4 torres = 16. El riesgo se paga mucho más que lo lineal.
- Se puede avanzar hasta `MaxSkip` (5) torres en un salto. Volver a una torre anterior no suma ni resta.
- Cuando `n ≥ 2`, aparece un **cartel grande y animado** en el centro de la pantalla, de color distinto según el nivel y con un sonido: "¡DOBLE! +4", "¡TRIPLE! +9", "¡CUÁDRUPLE! +16" y "¡QUÍNTUPLE! +25". El cartel aparece con un rebote de escala, el puntaje de arriba hace un "pop" y a los 1,2 s se desvanece.
- El cartel de pérdida pasa a decir "Perdiste: N puntos (torre T)".
- Los otros jugadores ven un mensaje corto en el chat del sistema cuando alguien hace un salto de 3 torres o más ("Agus hizo un TRIPLE +9").

**3. Brazos en molinete en el aire**
- Mientras está en el aire, el personaje gira los brazos en círculos (los hombros rotan sin parar, con el brazo izquierdo y el derecho desfasados medio giro). Las piernas se agitan un poco, como quien cae.
- Empieza suave al despegar y se acelera con la caída (más rápido cuanto más rápido cae). Al aterrizar se corta en unas décimas.
- Se hace con el mismo sistema procedural del agachado. `CrouchAnimator` pasa a llamarse `PoseAnimator` y maneja tres poses: agachado, estirón y molinete.
- **Para que lo vean los demás:** el remote `ChargeState(bool)` pasa a ser `PoseState("idle" | "charging" | "airborne")`. El servidor guarda los atributos `Pose` y `PoseStartedAt` en el personaje y cada cliente anima a los demás a partir de ellos.

**4. Del mar de lava a torres en el cielo**
- **Se saca la lava.** Abajo hay un **mar de nubes**: unas cuantas capas grandes, blancas y semitransparentes, y "bollos" de nube (esferas blancas agrupadas) repartidos cerca del recorrido. Todo sin colisión, a `CloudY` = 0.
- Los pilares de las torres bajan hasta perderse dentro de las nubes, así parecen columnas que salen de abajo.
- **Perder = caer dentro de las nubes:** si el personaje baja de `CloudKillY` (unos studs por debajo de la capa de nubes), pierde. No hay piso que te frene: caés y desaparecés en las nubes, que con el molinete de brazos queda muy bien.
- Las nubes acompañan al jugador que más avanzó, como antes la lava.

**5. El cielo cambia a medida que avanzás (la sensación de escaparte de la tierra)**
- **El recorrido sube de a poco:** la banda de alturas de las torres (`MinTowerTop`/`MaxTowerTop`) sube `ClimbPerTower` (0,8 studs) por torre. En la torre 100 estás unos 80 studs más arriba que al principio, y las caídas son cada vez más largas. Las nubes quedan siempre abajo, a la misma altura.
- **El ambiente se calcula en cada cliente** según su propia torre. La iluminación de Roblox es una sola por servidor, pero si se cambia desde el cliente cada jugador ve la suya. Así, dos jugadores en el mismo servidor ven cielos distintos según cuánto avanzó cada uno.
- Hay zonas que se mezclan de forma gradual entre una y otra:

| Torres | Zona | Cielo |
|---|---|---|
| 0–24 | Día | celeste claro, sol alto, nubes blancas |
| 25–49 | Atardecer | naranja y rosa, sol bajo |
| 50–74 | Anochecer | violeta, aparecen las primeras estrellas |
| 75–99 | Estratósfera | azul muy oscuro, muchas estrellas, las nubes se ven lejanas |
| 100+ | Espacio | negro, estrellas, sin atmósfera; la tierra se ve abajo como un borde curvo azul |

- Se hace con `Lighting` (ClockTime, Ambient, Brightness), `Atmosphere` (Density, Color, Haze), `Sky` (StarCount, CelestialBodiesShown) y `ColorCorrection`, interpolando según la torre. En el espacio, además, la gravedad podría bajar un poco, pero queda **para más adelante**, porque cambia toda la física y el generador.
- Al cambiar de zona aparece un cartel corto con su nombre ("ATARDECER", "ESPACIO").

**6. Se saca el resaltado de la torre siguiente.** No va a haber ninguna señal de cuál es la próxima.

**7. Más adelante (no en esta fase):** el diseño de las torres como rocas flotantes, que va con la Fase 4 de presentación.

**Aceptación de la Fase 2b:**
- El puntaje sube al aterrizar en una torre nueva (con 2 jugadores también).
- Saltando de la torre 1 a la 3 aparece "¡DOBLE! +4", y el puntaje sube 4.
- En el aire, los brazos giran en molinete y el otro jugador también lo ve.
- No hay lava: abajo hay nubes, y caer en ellas te hace perder.
- Pasando la torre 25 el cielo se pone de atardecer, y así sucesivamente. Para probar rápido, en Studio habrá un atributo de debug, `DebugStartTower` en `workspace`, que te hace arrancar desde esa torre.
- No hay ningún resaltado de la torre siguiente.

### Fase 2c: Sonido de recompensa, molinete hacia adelante y nubes con volumen

**1. Sonido de recompensa**
- Se reemplaza el "ping" por **campanitas propias**, generadas para este juego: un arpegio mayor que sube (do-mi-sol-do…) con timbre de campana y un acorde final. **Cuantas más torres saltaste, más notas tiene**, y con 3 o más se le suman destellos. Así el sonido escala igual que el premio.
- Archivos: `assets/sounds/bonus_2.ogg` … `bonus_5.ogg`. Para usarlos, Agustín los sube una vez a Roblox (Studio → Window → Asset Manager → Bulk Import, o en create.roblox.com → Development Items → Audio) y pega los IDs en `Config.BonusSoundIds`. Mientras no haya IDs, no suena nada (no se usa el ping).
- ~~Tic al sumar un punto normal~~: se sacó (Fase 2e), solo suenan los bonus.
- Si las campanitas no gustan, la alternativa es elegir sonidos del Creator Store (Toolbox → Audio, buscar "reward", "level up" o "chime", filtrando por los subidos por Roblox para que no haya problemas de permisos) y pegar esos IDs en el mismo lugar.

**2. Molinete hacia adelante, los dos brazos juntos**
- Se invierte el sentido del giro (hacia adelante, como quien trata de equilibrarse) y los dos brazos giran **sincronizados**, sin el desfase de medio giro.
- Queda configurable: `WindmillDirection` (1 o -1) y `WindmillArmOffset` (0 = juntos, 180 = alternados).

**3. Nubes con volumen (adiós a la "pileta")**
- **Por qué se veía mal:** la capa de abajo era un plano opaco y liso. Desde lejos, o con poca luz, parece agua gris. Además, con el ascenso del recorrido las nubes quedan cada vez más lejos.
- **Nubes en cada cliente:** las nubes son solo visuales, así que pasan del servidor a un `CloudController` en el cliente. Siempre se ubican **a una distancia fija debajo de la torre actual del jugador** (`CloudDepth` = 35 studs) y lo siguen suavemente. Así cada jugador ve su propio mar de nubes debajo, aunque estén a distintas alturas en el mismo servidor.
- **Perder sigue siendo caer en las nubes:** el servidor usa la misma regla. Perdés si bajás de `topY(torre actual) − CloudDepth − 12`.
- **Cómo se arman:**
  - **Bollos (cúmulos):** grupos de 5 a 9 esferas superpuestas de distintos tamaños. Las de abajo son más anchas y aplastadas, y las de arriba más chicas, lo que da la forma de "coliflor". Hay unos 70 grupos alrededor del jugador, con transparencias de 0 a 0,3 y material `SmoothPlastic` blanco con un poco de color según la zona.
  - **Niebla suave entre los bollos:** unos 16 `ParticleEmitter` con la textura de humo que viene con Roblox (`rbxasset://textures/particles/smoke_main.dds`): partículas enormes (40–80 studs), lentas y de larga vida. Rellenan los huecos y suavizan los bordes. La cantidad se configura con `CloudParticleRate`, para bajarla en el celular si hiciera falta.
  - **Capa base:** solo una, **muy transparente** (0,6), bien abajo, para que no se vea el vacío entre los bollos. Ya no hay ningún plano opaco.
- **El color cambia con la zona:** blancas de día, doradas y rosadas al atardecer, lilas al anochecer y azul oscuro y tenues en la estratósfera. **En el espacio desaparecen** con un fundido, y abajo solo queda oscuridad con un leve brillo azul, como el borde de la atmósfera. Se calcula con los mismos keyframes del cielo.
- Los pilares de las torres bajan hasta quedar por debajo de las nubes del jugador: el pilar llega hasta `topY − CloudDepth − 40`.

**Aceptación de la Fase 2c:**
- Con las campanitas cargadas, cada bonus suena distinto y más "rico" cuanto más grande es. Un punto normal hace un tic suave.
- En el aire los dos brazos giran juntos hacia adelante.
- Desde la torre 0 se ven nubes con volumen, no un plano. Desde la 98 siguen estando justo debajo, oscuras y tenues. Pasando la 100 desaparecen.
- Caer debajo de las nubes te hace perder, a cualquier altura.
- En el emulador de celular el juego sigue andando fluido.

### Fase 2d: Molinete corregido y nubes con mejor aspecto

**1. Molinete: por qué sigue girando mal**
- Las rotaciones se aplican en el sistema de coordenadas *propio* de cada articulación. En las articulaciones nuevas de Roblox (`AnimationConstraint`), el hombro izquierdo y el derecho pueden estar orientados en espejo, así que el mismo ángulo hace girar un brazo para adelante y el otro para atrás. Por eso cambiar el sentido no lo arregló.
- **Arreglo:** todas las poses se definen en coordenadas *del personaje* (X = derecha del personaje) y se convierten al sistema de cada articulación antes de aplicarlas, con `frame⁻¹ · R · frame`, donde `frame` es la rotación de `C0` (Motor6D) o de `Attachment0` (AnimationConstraint). Así "adelante" es adelante en las dos articulaciones, sin importar cómo las armó Roblox.
- "Hacia adelante" queda definido como en un molinete de equilibrio: **arriba de la vuelta la mano va hacia adelante**, los dos brazos juntos. `WindmillDirection = 1` es ese sentido.
- Esto también deja más firmes el agachado y los brazos hacia atrás al cargar.

**2. Nubes: opciones**

Hacer nubes lindas solo con esferas tiene un límite: se ven como bolas, y a la noche como bolas oscuras. Hay tres caminos:

| Opción | Cómo | A favor | En contra |
|---|---|---|---|
| **A. Modelos de nube del Creator Store** (recomendada) | Agustín busca en el Toolbox "cloud" (Modelos o Mallas) y elige 3 o 4 nubes que le gusten, de creadores verificados y **sin scripts adentro**. Las guarda como `.rbxm` en `assets/models/clouds/`. Rojo las sube a `ReplicatedStorage.CloudAssets` y `CloudController` las clona en vez de las esferas, con tamaño, rotación y espejado al azar para que no se repitan. | Se ven como nubes de verdad, con mallas suaves. Él elige la estética. Quedan versionadas en el repo. | Depende de encontrar una que guste. Hay que revisar que no tenga scripts y su licencia. |
| **B. Solo partículas** | Sacar las esferas y armar el mar entero con partículas grandes de humo (más emisores, más densas), con `LightInfluence` bajo para que de noche no queden negras. | No depende de assets externos. Se ve esponjoso desde arriba. | Las partículas "miran a la cámara" y desde cerca se nota. Dibujar muchas partículas transparentes cuesta en celulares. |
| **C. Malla propia en Blender** | Modelar 3 o 4 nubes "low-poly" y subirlas como MeshPart. | Control total del estilo. | Lleva tiempo y conocimiento de Blender. |

**En cualquier opción:**
- **De noche no quedan negras:** las nubes tienen un mínimo de brillo propio. En las mallas se usa un `SurfaceAppearance` claro o un leve `Highlight` de relleno. En las partículas, `LightEmission` y poco `LightInfluence`. Además, el color por zona se aplica más suave.
- Se mantienen la niebla de partículas entre nubes, el seguimiento a la torre del jugador y el fundido en el espacio.

**Aceptación de la Fase 2d:**
- En el aire, los dos brazos giran juntos y, arriba de la vuelta, las manos van hacia adelante.
- Las nubes se ven como nubes desde la torre 0 y desde la 98: no como bolas, y de noche tampoco como manchas negras.

### Fase 3: Guardar progreso y tabla de líderes

- `DataService.luau`: guarda el récord con `UpdateAsync`, carga al entrar y guarda al salir y en `BindToClose`. Con reintentos, y sin perder datos si falla la carga (en ese caso no sobrescribir).
- ~~`leaderstats` y tabla de jugadores~~: hecho en `RunTracker.luau` y `ScoreboardController.luau` (tabla propia, siempre a mano, con botón para ocultarla), con dos columnas, **Puntos** (partida actual, ordena la tabla) y **Récord**.
- `LeaderboardService.luau`: un cartel físico cerca de la torre 0 con el top 10 global (OrderedDataStore, actualizado cada 60 s).

**Aceptación:** el récord sobrevive al salir y volver a entrar (requiere publicar el lugar y activar *Enable Studio Access to API Services*). El cartel muestra los mejores puntajes.

- **Hecho (31/12/2026)** en `DataService.luau` y `LeaderboardService.luau`. Siempre se guarda el mayor entre lo guardado y lo nuevo, así una carga fallida no pisa nada. Lo jugado en Studio va a un guardado aparte, y con `DebugStartTower` no se guarda.
- **Ajuste (30/12/2026):** el cartel va en el fondo del lobby, no cerca de la torre 0, y ordena por **la torre más alta alcanzada en el Clásico**, entre los jugadores de todos los servidores.

### Lobby, modos y orden de trabajo (decidido el 30/12/2026)

**Orden:** 1) lobby y jugadores cercanos semitransparentes, 2) récords guardados y cartel global (Fase 3), 3) modo Carrera, 4) tienda.

**1. Lobby**
- Plataforma grande de piedra, con el mismo estilo que las primeras torres, detrás de la torre 0 y fuera del alcance de un salto. Está en el mismo servidor: se entra a un modo sin pantalla de carga.
- Un portal por modo: **Clásico** (el recorrido infinito) y **Carrera**. El fondo queda libre para el cartel y la tienda.
- Al entrar al juego se aparece en el lobby. Al perder en el Clásico se reaparece directo en la torre 0. Para volver al lobby hay un botón (doble toque, porque termina la partida).
- El servidor guarda el modo de cada jugador en su atributo `Mode` (`lobby`, `classic` o `race`). Código: `LobbyService`, `ModeService` y `LobbyController`.
- Durante la partida, los otros jugadores se vuelven semitransparentes cuando están cerca o tapan la vista (`NearbyFade`). En el lobby se ven normales.
- **Rediseño (31/12/2026):** plataforma de 72 studs con emblema, muros rotos, columnas, pasto y braseros, y portales con arco, runas y remolino. Se genera con `assets/models/lobby/kit_lobby.py`; colores en `LobbyStyle.luau` y colisiones en `LobbyLayout.luau` (generado). El recorrido del Clásico se sigue viendo desde el lobby.
- Tamaño de servidor: 10 a 12 jugadores. Se configura al publicar.

**3. Carrera**
- Recorrido propio, nuevo en cada carrera y separado del Clásico. Largan todos juntos.
- **Punto de control cada 10 torres** (coincide con las de descanso): al caer se sigue desde el último.
- Gana el primero que llega a la meta; si se acaba el tiempo, el que llegó más lejos. Valores para empezar a probar: meta en la torre 50 y 5 minutos.
- Al anotarse se sigue jugando al Clásico hasta que haya al menos 2 anotados.
- **Implementación (31/12/2026):** `RaceService` (anotados, fases, puestos), `RaceCourse` (recorrido, puntos de control y meta), `RaceHud` (interfaz) y `ActiveCourse` (qué recorrido mira cada cliente). `Mode` suma el valor `race`. Los valores están en `Config` (`Race...`).
- Uno se anota parándose en el portal naranja del lobby, o con el botón que aparece abajo cuando ya hay alguien anotado (también desde el Clásico). Con 2 anotados arranca una cuenta de 20 segundos para que se sume más gente, y al largar se corta la partida del Clásico (el récord queda).
- Cuando llega el primero, los demás tienen 30 segundos para terminar. Si queda uno solo en carrera, gana. Después se vuelve al lobby.
- El puesto lo define la torre más lejana alcanzada (aunque después se caiga); si empatan, quien llegó antes. En la carrera no se suman puntos ni récord.

**Aceptación de la Carrera:**
- Con un solo anotado no larga y se puede seguir jugando al Clásico.
- Con 2, los dos largan juntos después del 3, 2, 1, y nadie se puede mover antes.
- Al caer se reaparece en el último punto de control, mirando a la torre siguiente.
- Al llegar uno a la meta se ve quién ganó, y los dos vuelven al lobby.
- El botón Lobby (dos toques) abandona la carrera.

**4. Tienda**
- En el lobby. La segunda vida sería solo para el Clásico, para que la carrera no sea pagar para ganar. Falta decidir si una partida con vida comprada cuenta para el top global.

**Aceptación del lobby:**
- Al entrar, la intro termina en la plataforma, mirando a los dos portales, y no se ve el puntaje.
- El portal del Clásico lleva a la torre 0; el de Carrera anota para la próxima carrera, sin mover al jugador.
- Al perder en el Clásico se reaparece en la torre 0. Con el botón Lobby (dos toques) se vuelve a la plataforma, también en pleno salto.
- Caerse del lobby devuelve al lobby, sin cartel de "Perdiste".
- Con 2 jugadores en el Clásico, el otro se vuelve semitransparente al acercarse y normal al alejarse.

### Fase 4: Sensación y presentación

- Cámara: la de tercera persona de Roblox (porque se apunta con ella), con zoom limitado entre unos 10 y 25 studs para que la perspectiva sea parecida en cada salto. Es clave para que estimar la distancia se sienta justo.
- Una animación de tropiezo prolija para el trastabilleo.
- Al cargar, el personaje se agacha (escala o animación) y suena un tono que sube.
- Al aterrizar, un poco de polvo y un sonido. Al caer a la lava, un splash y un sonido.
- Colores de torres que cambian por zonas cada 25 torres, para que se note el avance.

**Aceptación:** se puede jugar cómodo en PC y en el emulador de celular de Studio, y cada salto y cada caída "se sienten".

### Fase 5: Rejugabilidad

- **Monedas:** 1 por torre alcanzada, guardadas en DataService.
- **Tienda de estelas y colores** del personaje, pagados con monedas y solo cosméticos.
- **Hitos:** cada 25 torres, un mensaje para todo el servidor ("Agus llegó a 50 🔥").
- **Desafío diario (opcional):** una segunda pista con semilla `año-mes-día`, igual para todos, y su propia tabla de líderes del día.

**Aceptación:** las monedas se acumulan entre sesiones, se puede comprar y equipar una estela y la compra queda guardada.

## 8. Plataformas: celular y PC primero, consola también

Según el informe anual de Roblox de 2024, **cerca del 80% de los usuarios diarios juegan desde el celular, el 17% desde PC y el 3% desde consolas** (Xbox y PlayStation juntas). La guía oficial de Roblox también recomienda diseñar la interfaz primero para el celular. Por eso:

**Celular (la prioridad)**
- Un **botón de salto propio**, grande (unos 110 px), abajo a la derecha, donde va el pulgar. Se **mantiene apretado** para cargar y se suelta para saltar. Mientras tanto, el otro dedo puede mover la cámara para apuntar.
- Para caminar queda el joystick de Roblox, a la izquierda. El botón de salto nativo se oculta.
- La barra de carga va arriba del botón, para que se vea sin que el dedo la tape.
- La interfaz respeta el área segura (`ScreenGui.ScreenInsets = DeviceSafeInsets`) y escala con la pantalla (`UIScale` o tamaños con `Scale`, no en píxeles fijos).
- **Rendimiento:** pocas partes (las torres viejas se borran), materiales simples, partículas cortas y `StreamingEnabled` activado. La meta es que vaya a 60 fps en un celular de gama media.
- Probar siempre con el emulador de dispositivos de Studio (Test → Device), en un teléfono chico y en una tablet.

**Consola (PlayStation y Xbox): soportada, con un nivel de pulido menor**
- Tiene que funcionar bien, con el mismo esquema que el celular: stick izquierdo para caminar y para el control en el aire, stick derecho para la cámara (apuntar) y **botón A / Cruz** para cargar el salto (mantener y soltar), vía `ContextActionService` con `ButtonA`.
- Toda la interfaz tiene que poder usarse con el joystick, incluida la tienda de la Fase 5 (`GuiService.SelectedObject`), y con textos legibles en una tele.
- Se prueba al cierre de cada fase, pero el ajuste fino (sensación, tamaños, tiempos) se hace primero para celular y PC.

**PC**
- Espacio para cargar, WASD para moverse y el mouse para la cámara.

**Aceptación transversal (desde la Fase 1):** cada fase tiene que sentirse muy bien en PC y en el emulador de celular de Studio, y funcionar correctamente con un joystick, antes de darla por terminada.

## 9. Instrucciones para quien implemente (Sonnet)

- Usar Luau con `--!strict` y los tipos de cada módulo. Ningún número suelto: todo va en `Config.luau`.
- Respetar la estructura de la sección 5. Si hace falta un archivo nuevo, ponerlo en la carpeta correspondiente.
- Nada de crear instancias a mano en Studio. Todo se crea por código o en `default.project.json`, para que viva en el repo.
- Implementar **una fase por PR**. Al terminar, describir en el PR cómo probarla en Studio según los criterios de aceptación. No avanzar a la fase siguiente hasta que Agustín la apruebe.
- No hay forma de correr Studio desde el entorno de desarrollo. Hay que verificar con `rojo build`, `selene` y `stylua --check`, y dejar logs de debug claros (`[Jump]`, `[Course]`, `[Run]`) para que Agustín pueda reportar qué ve.

## 10. Decisiones tomadas

1. **Pista de carga:** el personaje se agacha (sin barra).
2. **Abajo:** lava (la estética se puede cambiar después).
3. **Carga:** sube hasta el máximo y se queda ahí. Ir a fondo tiene el costo del trastabilleo.
4. **Recorrido:** compartido entre todos los jugadores del servidor.
5. **Caminar y control en el aire:** sí, con velocidad reducida en la torre y control limitado en el aire.
6. **Plataformas:** la experiencia tiene que ser particularmente buena en celular y PC. La consola también se soporta y se prueba, pero con un nivel de pulido menor.

## Fase 2e (ajustes)

- Se sacó el "tic" al sumar una torre normal: solo suenan los bonus.
- Bug del bonus acumulado: con saltitos rápidos de a una torre, el servidor a veces no llegaba a confirmar un aterrizaje antes del siguiente y lo contaba como salto doble, triple, etc. Ahora cada salto informado guarda de qué torre despegó y se puntúa por separado (1 + 1 + 1), aunque se confirmen todos juntos.
- Distancias más variadas: el hueco entre bordes se sortea entre `MinEdgeGap` y una fracción del alcance real (45% al principio, 85% desde la torre 60), y se vuelve a sortear si queda parecido al anterior. Verificado: 300 semillas × 500 torres, todas alcanzables y sin superposiciones.

## Fase 2f: caída larga al perder

- Antes se perdía apenas 47 studs debajo de la torre, así que desde el espacio se pasaba de golpe a la torre 0 de día.
- Ahora la caída es más profunda cuanto más alto estás (`Fall.luau`: hasta 330 studs extra desde la torre 100, unos 3,5 s con velocidad tope de 110 studs/s). El servidor usa el mismo cálculo para saber cuándo matar.
- Efectos durante la caída (`FallController`): el cielo baja de zona en zona hasta el día, el mar de nubes se acerca desde abajo y se lo atraviesa, se abre el campo visual, pasan líneas de viento y al entrar en las nubes la pantalla se pone blanca hasta reaparecer.
- Pendiente: un sonido de viento (hace falta subir un audio).

## Fase 2g: torres hundidas en las nubes y caída por zonas

- Los pilares ahora miden 900 studs: su base nunca queda a la vista y al caer se ven pasar.
- Cada torre lleva 3 nubes chicas alrededor del pilar, a la altura del mar de nubes (solo en el cliente).
- La caída se calcula por zonas: 1,3 s por cada zona del cielo subida (una cada 25 torres), a 110 studs/s. Desde el espacio son unos 5,5 s.
- `Workspace.FallenPartsDestroyHeight = -5000` (en default.project.json), para que Roblox no borre al personaje en caídas hondas.
- Desde la torre 100 (`FloatingFromTower`, el espacio) las torres ya no tienen pilar: son una roca flotante de tres escalones que se afina hacia abajo, sin nubes alrededor. Las de abajo siguen con el pilar largo que se pierde en las nubes.

## Fase 2h: aspecto de las torres

- Nuevo `TowerStyle` (servidor): la tapa sigue igual (cuadrada, plana, es lo que se pisa y valida el servidor); todo lo demás es decoración sin colisión ni rayos.
- Cada torre: tapa con material del tema, borde que asoma apenas, capa de tierra, pilar de piedra y 8 a 12 rocas giradas al azar medio hundidas en los costados (hasta 45 studs debajo de la tapa).
- Temas por zona (cada 25 torres, mezclados ±3 cerca del cambio): día (pasto y piedra), atardecer (pasto seco y arenisca), anochecer (nieve y pizarra), estratósfera (hielo y basalto), espacio (roca flotante con cristales de neón).
- Cada torre usa su propia semilla: si se borra y vuelve a crearse, queda igual.

## Fase 2i: casco de astronauta

- `HelmetService` (servidor): al llegar a la torre 74 (`HelmetFromTower`, la anterior a la estratósfera) el personaje recibe un casco de burbuja de vidrio con aro metálico, que aparece creciendo. Si un salto se saltea la 74, se lo pone en la primera torre en la que aterrice después.
- Es un accesorio en el centro de la cara: se adapta a cualquier avatar. Oculta pelo, sombreros y accesorios de la cara para que no atraviesen el vidrio. Al morir, el personaje nuevo aparece sin casco.

## Fase 2j: cinemáticas

- `CinematicPlayer` (cliente): toma la cámara, pone franjas de cine, se saltea con toque, clic, Espacio o A, bloquea el salto y devuelve la cámara con una transición suave.
- Gestos procedurales en `PoseAnimator.setLocalGesture`: "helmet" (manos arriba de la cabeza) y "celebrate" (mano en la cintura y puño arriba que bombea).
- `Cinematics`:
  1. Intro (solo al entrar, no en modo debug): cae desde 150 studs sobre la torre 0, cámara de costado mirando hacia arriba, golpe con agachada, polvo y temblor, y la cámara se acomoda detrás.
  2. Casco (al cruzar la torre 74): plano de frente, levanta las manos y el servidor pone el casco con `HelmetCinematicDelay` (1 s) de retraso.
  3. Quíntuple: la cámara gira alrededor mientras festeja.
  4. Reentrada (caída larga desde la torre 100+): cámara abajo mirando la cara, fuego y luz delante del casco que crece y se apaga antes de las nubes. Es solo visual en el propio cliente.

## Animación del salto (poses de Blender)

- Las poses y los tiempos del agachado, el despegue, el aire y el aterrizaje salen de Blender y están en `src/client/JumpPoses.luau`. `PoseAnimator` las aplica a las articulaciones, así que no hay que subir ninguna animación a Roblox. Reemplaza al agachado y al estirón procedurales.
- El agachado sigue bajando parejo con la carga: es la pista de la fuerza del salto.
- En el aire se estima cuánto falta para tocar una torre y las piernas se preparan justo antes. En los saltos cortos los gestos son más rápidos y más chicos; en los largos se sostiene la pose.
- La flexión al aterrizar depende de la velocidad de caída (`LandingFullSpeed`, `LandingMinStrength`). Si el jugador camina, enseguida le deja las piernas a la caminata.
- La caída reemplaza al molinete: manotea con los brazos alternados, patalea y al rato se cansa (`JumpPoses.fall`). Aparece al caminar fuera del borde o, después de un salto, cuando ya bajó `FallMissDepth` studs por debajo de donde saltó y no hay ninguna torre a la vista.

## Arreglo: bonus DOBLE al avanzar una sola torre

- **Causa:** el cliente buscaba la torre con un rayo desde el centro del personaje. Al caer con los pies en el borde, el rayo pasaba por al lado, ese aterrizaje no se avisaba y el salto siguiente se contaba desde la torre anterior (+4 en lugar de +1 y +1). Pasaba lo mismo al caerse caminando a una torre más baja.
- **Arreglo:** la torre se busca comparando la posición con cada tapa, con un margen para el borde (`TowerEdgeMargin`). Cliente y servidor usan la misma cuenta (`TowerFooting.luau`). Además, se avisa mientras está parado y justo antes de saltar, no solo al aterrizar.

## Nubes: de cúmulos sólidos a niebla

- **Causa de que taparan la torre siguiente:** los modelos de nube medían hasta 90 studs de alto y estaban centrados a 35 studs por debajo de la torre, así que los más grandes la pasaban por unos 10 studs.
- **Techo de la niebla:** nada sube más de `CloudTop` studs sobre el nivel de la niebla, y ese nivel baja si hace falta para quedar `CloudClearance` studs por debajo de las próximas `CloudLookAhead` tapas.
- **Aspecto:** un fondo y dos capas translúcidas que se mueven despacio, más bocanadas de partículas en el campo y alrededor de cada pilar. Las texturas salen de un volumen hecho en Blender (`assets/textures/clouds`). Reemplaza a los modelos del Creator Store.
- La textura de las capas está en `FogLayer.model.json` porque `EmissiveMaskContent` (el brillo propio de noche) no se puede escribir desde un script del juego.
