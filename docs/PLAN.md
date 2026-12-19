# Plan del juego: saltos entre torres

> Documento para implementar por fases. Cada fase termina con criterios de aceptación que Agustín prueba en Studio antes de seguir con la siguiente.

## 1. La idea en una frase

El jugador está parado sobre una torre. **Mantiene apretado Espacio** para cargar un salto. Cuanto más lo mantiene, más lejos llega, pero no ve dónde va a caer. Si llega a la torre siguiente, suma un punto. Si no llega, cae a la lava, pierde y vuelve a empezar desde la primera torre. Las torres varían en distancia, altura y tamaño, y el juego se va haciendo más difícil.

## 2. Reglas del juego

| Regla | Decisión |
|---|---|
| Movimiento | **No se puede caminar.** El único control es cargar y soltar el salto. Sin esta regla, el jugador podría acercarse al borde caminando y se perdería la gracia. |
| Dirección del salto | **Automática.** Al aterrizar, el personaje gira solo hacia la torre siguiente. El jugador decide únicamente la fuerza. |
| Carga | Arranca al apretar Espacio (en el celular, un botón en pantalla, y en el joystick, el botón A). Llega al máximo en `ChargeTime` segundos y ahí se queda fija. Se suelta el botón y salta. |
| Cuándo se puede cargar | Solo con el personaje en el piso y quieto. Si se aprieta en el aire, no pasa nada. |
| Pista visual | Una barra de carga sin marcas de distancia, el personaje que se agacha y un sonido que va subiendo de tono. No hay ninguna línea de trayectoria. |
| Aterrizaje | Al tocar la parte de arriba de una torre se frena el movimiento horizontal, para que el personaje no se resbale del borde. El próximo salto sale desde donde aterrizó, sin centrarlo. Eso también es parte del desafío. |
| Puntaje | Es el número de la torre más lejana a la que llegó en esa partida. Saltarse una torre está permitido, si alguien llega. |
| Muerte | Caer por debajo del nivel de la lava (o tocarla). Muestra el puntaje y, al rato, vuelve a la torre 0. |
| Reinicio | Rápido, en 1,5 segundos, sin pantalla de carga. En este tipo de juego el "una más" depende de que reiniciar sea instantáneo. |
| Multijugador | Todos los jugadores del servidor comparten el **mismo recorrido**, pero no chocan entre sí. Así se ven unos a otros saltando y cayendo, que es parte de lo divertido. |

## 3. Física del salto

Se aplica una velocidad inicial al `HumanoidRootPart` en la dirección a la que mira el personaje, con un **ángulo fijo**:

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

**Alcance teórico** (lo usa el generador para que toda torre se pueda alcanzar), con desnivel `Δh` (positivo si la torre de destino está más alta):

```
vy = v*sin(θ),  vx = v*cos(θ)
disc = vy² − 2·g·Δh        (si es < 0, no se llega a esa altura)
t = (vy + sqrt(disc)) / g
alcance = vx · t
```

Con v=110: Δh −15 → 74 studs, Δh 0 → 62, Δh +8 → 52, Δh +15 → 36.

### Cómo se controla al personaje durante el salto (punto de riesgo)

El personaje lo controla el `Humanoid`, que puede frenar o desviar el vuelo. El plan es el siguiente:

1. Apagar los controles por defecto con el PlayerModule: `require(player.PlayerScripts:WaitForChild("PlayerModule")):GetControls():Disable()`. Eso saca WASD, el joystick y el botón de salto del celular.
2. Desactivar el salto nativo con `Humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)` y `JumpPower = 0`.
3. Al soltar, setear `HumanoidRootPart.AssemblyLinearVelocity = vector` y `Humanoid:ChangeState(Enum.HumanoidStateType.Freefall)`.
4. **Verificarlo en la Fase 1:** la distancia real tiene que coincidir con la fórmula, con un error menor al 10%. Si el Humanoid frena el movimiento horizontal en el aire, la alternativa es poner `Humanoid.PlatformStand = true` mientras vuela (el vuelo queda totalmente balístico) y volver a `false` al aterrizar, enderezando el personaje.

El personaje es propiedad del cliente en la red, así que **el salto se calcula y se aplica en el cliente**. El servidor solo valida dónde aterriza y si murió (ver sección 6).

## 4. Generación de torres

- El recorrido es **infinito** y lo genera el **servidor** en `workspace.Course`, con un `Random` que usa una semilla fija por servidor.
- Cada torre es un `Part` anclado con los atributos `Index` (0, 1, 2, …) y `TopY`. Arriba lleva una tapa de color distinto para que se note bien dónde hay que caer.
- Siempre hay al menos `TowersAhead = 15` torres generadas por delante del jugador que más avanzó. Las que quedan muy atrás de todos se borran, para no acumular partes.
- La torre 0 es grande (12×12) y sirve de punto de inicio.

### Dificultad según el número de torre `n`

`d = clamp(n / 60, 0, 1)` es el progreso de dificultad, que llega al máximo en la torre 60.

| Parámetro | Fácil (d=0) | Difícil (d=1) |
|---|---|---|
| Distancia horizontal entre centros | 14–22 studs | 22–48 studs |
| Desnivel respecto de la anterior | ±2 | −12 a +10 |
| Lado de la tapa (cuadrada) | 10 | 4 |
| Giro de dirección respecto de la anterior | ±10° | ±45° |

**Garantía de que se puede llegar:** después de sortear la distancia y el desnivel, si la distancia supera el 85% del alcance máximo para ese `Δh`, se achica hasta ese 85%. Además, la altura absoluta se mantiene entre `MinTowerTop` y `MaxTowerTop`, para que nada quede bajo la lava ni demasiado alto.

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
    JumpController.luau   input, carga, aplicar velocidad, detectar aterrizaje y girar hacia la próxima torre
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
- `JumpPhysics.luau` y `JumpController.luau`: desactivar caminar y el salto nativo, cargar con Espacio, ButtonA o un botón táctil, y aplicar la velocidad.
- Una barra de carga mínima en `HudController.luau`.
- Unas 5 torres fijas de prueba, creadas por código en el servidor a distancias conocidas (15, 25, 35, 45 y 55 studs) y un piso de "lava" que por ahora solo te devuelve a la torre 0.
- Borrar el ejemplo de monedas pasivas.

**Aceptación:** no se puede caminar ni usar el salto normal. Mantener Espacio carga la barra y al soltar el personaje salta en la dirección en que mira. Con carga mínima no se llega a la torre de 15 y con la máxima se llega a la de 55. La distancia real coincide con `maxRange` con un error menor al 10% (dejar un `print` de debug con la distancia medida). En el aire no hay control.

### Fase 2: Recorrido infinito, muerte y puntaje

- `TowerGenerator.luau` y `CourseService.luau`, con la generación y la dificultad de la sección 4.
- `RunService.luau` con la validación de la sección 6.
- Al aterrizar: frenar el movimiento horizontal, girar hacia la torre `i+1` y avisar al servidor con `Landed(i)`.
- Una lava visible (un Part grande de material Neon naranja con un poco de transparencia) en `LavaY`.
- HUD con el puntaje actual, el récord de la sesión y una pantalla de "Perdiste: N torres" de 1,5 s antes de reiniciar.
- Jugadores sin colisión entre sí (CollisionGroup `Players`).

**Aceptación:** se puede jugar sin fin. Las primeras 10 torres son fáciles y alrededor de la 40 ya cuesta. Nunca aparece una torre imposible (probar 200 torres con un script de debug que calcule distancia contra `maxRange`). Caer a la lava muestra el puntaje y te devuelve al inicio. Con 2 jugadores (Test → Clients and Servers → 2 Players) se ven entre sí, no chocan y cada uno tiene su puntaje.

### Fase 3: Guardar progreso y tabla de líderes

- `DataService.luau`: guarda el récord con `UpdateAsync`, carga al entrar y guarda al salir y en `BindToClose`. Con reintentos, y sin perder datos si falla la carga (en ese caso no sobrescribir).
- `leaderstats` con el récord, para que se vea en la lista de jugadores.
- `LeaderboardService.luau`: un cartel físico cerca de la torre 0 con el top 10 global (OrderedDataStore, actualizado cada 60 s).

**Aceptación:** el récord sobrevive al salir y volver a entrar (requiere publicar el lugar y activar *Enable Studio Access to API Services*). El cartel muestra los mejores puntajes.

### Fase 4: Sensación y presentación

- Una cámara fija atrás y arriba del personaje, mirando hacia la torre siguiente, para que se pueda estimar la distancia de forma consistente. Es clave para que el juego se sienta justo.
- Al cargar, el personaje se agacha (escala o animación) y suena un tono que sube.
- Al aterrizar, un poco de polvo y un sonido. Al caer a la lava, un splash y un sonido.
- Colores de torres que cambian por zonas cada 25 torres, para que se note el avance.
- Un botón táctil grande para celular.

**Aceptación:** se puede jugar cómodo en PC y en el emulador de celular de Studio, y cada salto y cada caída "se sienten".

### Fase 5: Rejugabilidad

- **Monedas:** 1 por torre alcanzada, guardadas en DataService.
- **Tienda de estelas y colores** del personaje, pagados con monedas y solo cosméticos.
- **Hitos:** cada 25 torres, un mensaje para todo el servidor ("Agus llegó a 50 🔥").
- **Desafío diario (opcional):** una segunda pista con semilla `año-mes-día`, igual para todos, y su propia tabla de líderes del día.

**Aceptación:** las monedas se acumulan entre sesiones, se puede comprar y equipar una estela y la compra queda guardada.

## 8. Instrucciones para quien implemente (Sonnet)

- Usar Luau con `--!strict` y los tipos de cada módulo. Ningún número suelto: todo va en `Config.luau`.
- Respetar la estructura de la sección 5. Si hace falta un archivo nuevo, ponerlo en la carpeta correspondiente.
- Nada de crear instancias a mano en Studio. Todo se crea por código o en `default.project.json`, para que viva en el repo.
- Implementar **una fase por PR**. Al terminar, describir en el PR cómo probarla en Studio según los criterios de aceptación. No avanzar a la fase siguiente hasta que Agustín la apruebe.
- No hay forma de correr Studio desde el entorno de desarrollo. Hay que verificar con `rojo build`, `selene` y `stylua --check`, y dejar logs de debug claros (`[Jump]`, `[Course]`, `[Run]`) para que Agustín pueda reportar qué ve.

## 9. Decisiones abiertas (para que Agustín confirme)

1. **¿Se ve la barra de carga?** El plan dice que sí, pero sin marcas. Otra opción más difícil es no mostrar barra, solo el agacharse y el sonido.
2. **¿Qué hay abajo?** El plan asume lava. Los pinchos o el vacío cambian solo la estética.
3. **¿La carga se queda en el máximo o sube y baja?** El plan dice que se queda en el máximo. Que oscile (sube, baja, sube) castiga mantener apretado demasiado tiempo y suma tensión.
4. **¿Recorrido compartido o uno por jugador?** El plan dice compartido.
