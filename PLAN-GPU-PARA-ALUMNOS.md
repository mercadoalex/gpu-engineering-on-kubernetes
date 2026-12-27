# Plan: GPU real para los alumnos del curso (v2)

Proyecto: `gpu-engineering-on-kubernetes`
Estado: borrador. Falta la prueba de red.

## 1. El problema

El curso corre en Iximiuz Labs. Esa plataforma no ofrece GPUs.
Los módulos 1 a 5 funcionan sin GPU (simulados con KWOK). Los módulos 6 a 8 necesitan una GPU real.

## 2. Idea central

| Parte | Módulos | Dónde corre | GPU real |
|---|---|---|---|
| Tier 1 | 1 a 5 | Iximiuz Labs (simulado) | No |
| Tier 2 | 6 a 8 | Clúster GPU externo, tuyo | Sí |

El alumno sigue en Iximiuz. Desde ahí usa `kubectl` contra el clúster externo.

## 3. Dos vías: NVIDIA y AMD

El curso hoy enseña solo NVIDIA. Se agrega una vía AMD.

| Tema | Vía NVIDIA | Vía AMD |
|---|---|---|
| GPU | L4 (24 GB) en GCP | MI300X en AMD Developer Cloud |
| Instalador en Kubernetes | NVIDIA GPU Operator | AMD GPU Operator |
| Recurso en el nodo | `nvidia.com/gpu` | `amd.com/gpu` |
| Métricas | DCGM | AMD Device Metrics Exporter |
| Partir la GPU | MIG (solo A100/H100) | Modos de partición (CPX/SPX) |
| Inferencia | vLLM (CUDA) | vLLM (ROCm) |

Qué es común y se enseña una sola vez: Kueue, Volcano, KWOK, cuotas, Grafana, alertas.
Qué cambia: módulos 5 (métricas), 6 (operador y partición) y 7 (vLLM).

Regla: la vía NVIDIA es la principal. La vía AMD es un camino paralelo en los módulos 5 a 7.

## 4. Correcciones respecto a la v1

1. Tier 1 es módulos 1 a 5, no 1 a 4.
2. La L4 no tiene MIG. La lección `3.lesson-mig-partition-a100` pide A100. Se hace como demo en vivo o con una A100 aparte.
3. El GPU Operator de NVIDIA no sirve en GPU AMD. La vía AMD necesita sus propias lecciones.
4. El kubeconfig del alumno dura poco (token con caducidad).

## 5. Opciones comparadas

| # | Opción | Costo | Esfuerzo | Riesgo |
|---|---|---|---|---|
| 1 | Clúster GPU compartido, solo en horas de clase | Bajo | Medio | Medio |
| 2 | Cada alumno crea su GPU con Terraform | Medio | Medio | Costo por alumno |
| 3 | Demo en vivo y resultados pregrabados | Casi cero | Bajo | Menos práctica |
| 4 | Mover todo a otra plataforma | Variable | Alto | Perder Iximiuz |

## 6. Recomendación: opción 1

- NVIDIA: GKE en GCP, 1 nodo `g2-standard-4` con 1 L4. Escala a cero cuando nadie lo usa.
- AMD: 1 nodo MI300X en AMD Developer Cloud, prendido solo en sesión.
- Cada alumno: un namespace, un kubeconfig con token que caduca, una cuota de 1 GPU.
- Kueue pone la fila de GPU entre alumnos.
- Tope de gasto con alerta de presupuesto.

Terraform de la vía NVIDIA: `terraform/gpu-cluster/` (ver su `README.md`).

## 6b. Decisión: cada alumno practica MIG en su propia A100

Hallazgo: para activar MIG hay que ser administrador del nodo. Un kubeconfig limitado a un namespace NO alcanza.
Por eso el clúster compartido sirve para los módulos 6 y 7 (L4), pero no para MIG.

Para MIG: una VM A100 por alumno, con su propio k3s de un solo nodo. El alumno es admin de ahí.

Cómo pasa la señal desde Iximiuz (de más simple a más segura):

| # | Vía | Simple | Seguro | Nota |
|---|---|---|---|---|
| A | `kubectl` directo al API (puerto 6443) de la VM | Sí | Medio | Firewall solo a la IP del lab. Token propio. |
| B | VPN privada (Tailscale, llave efímera por alumno) | Sí | Alto | Sin puertos abiertos. Hay que probar que corra en el lab. |
| C | SSH a la VM | Sí | Medio | Alumno trabaja dentro de la VM. Pierde el flujo de Iximiuz. |

Recomendado: B. Plan B de la B: A.

Controles de costo y seguridad:
- La VM se borra sola a las N horas (`max_run_duration` + `DELETE`). Por defecto 3 h.
- Spot por defecto. Una VM por alumno, nombre y etiqueta con el alumno.
- Un botón "pedir GPU" (después): un servicio pequeño que corre Terraform con el nombre del alumno.
- Precio del curso debe cubrir: ~3 h x costo A100 por alumno (estimado 4 a 12 USD, a verificar).
- Cuota de A100 en GCP: una por alumno a la vez. Hay que pedirla con tiempo.

Terraform de la VM: `terraform/gpu-student-vm/`.

Tailscale se instala en la imagen del playground (rootfs), no lo instala el alumno. La llave NO va en la imagen: se da por alumno al empezar.

Pendiente: imagen pre-horneada (driver, k3s e imágenes del GPU Operator) para que la VM esté lista en minutos.

## 7. Bloqueantes por revisar

- [x] Los labs de Iximiuz salen a internet y al puerto 6443 (probado 2026-12-26).
- [x] El lab tiene `/dev/net/tun` y puede bajar el instalador de Tailscale (probado 2026-12-26).
- [x] `tailscale up` conecta desde el lab (probado 2026-12-26; hubo que arrancar `tailscaled` a mano).
- [ ] Los términos de AMD Developer Cloud permiten compartir la GPU con alumnos.
- [ ] El kubeconfig de alumno solo toca su namespace.
- [ ] Hay un tope de gasto y apagado automático.
- [ ] Cuota de A100 suficiente para los alumnos a la vez.
- [ ] La cuota de GPU de GCP (L4) está aprobada en el proyecto.

## 8. Prueba de viabilidad de red (30 minutos)

1. Crea un lab sencillo en Iximiuz.
2. Copia ahí un kubeconfig de prueba de un clúster externo.
3. Corre `kubectl get nodes`.
4. Si lista los nodos, la opción 1 es viable.
5. Si falla por red, usa la opción 3 para los módulos 6 y 7, y la opción 1 solo para el capstone.

## 9. Plan de trabajo

| Paso | Qué | Estado |
|---|---|---|
| 1 | Prueba de viabilidad de red | Hecho (2026-12-26) |
| 2 | Preguntar a Iximiuz por salida a internet | Pendiente |
| 3 | Leer términos de créditos AMD | Pendiente |
| 4 | Clúster con 1 nodo L4 con Terraform | Escrito, sin aplicar |
| 5 | Namespaces, kubeconfig y cuotas (`student-access.sh`) | Escrito, sin probar |
| 6 | Kueue sobre el clúster | Pendiente |
| 7 | Apagado automático y tope de gasto | Parcial (escala a cero + presupuesto) |
| 8 | Vía AMD: clúster, lecciones y pruebas | Pendiente |
| 9 | VM A100 por alumno para MIG (`gpu-student-vm`) | Probado (2026-12-26) |
| 10 | Imagen pre-horneada para la VM A100 | Pendiente |
| 11 | Botón o servicio para pedir GPU | Pendiente |
| 12 | Probar con 1 alumno | Pendiente |

## 10. Plan B si la red falla

- Módulos 6 a 7: demo en vivo y resultados pregrabados.
- Capstone: sesión en vivo con el clúster compartido.

## 11. Comparación NVIDIA y AMD (para el programa de AMD)

Correr el módulo 7 (vLLM) en las dos GPUs y medir:

| Medida | L4 (NVIDIA) | MI300X (AMD) |
|---|---|---|
| Tokens por segundo | ? | ? |
| Costo por hora | ? | ? |
| Pasos para instalar | ? | ? |
| Problemas encontrados | ? | ? |

Nota: L4 y MI300X son GPUs de tamaño muy distinto. Mide también un modelo que quepa en las dos y di el tamaño en el cuadro.

## 12. Chips alternativos (sin casarse con uno)

Regla: NVIDIA es la vía principal. Otro chip entra si es más barato y tiene operador para Kubernetes.

| Chip | Dónde se renta | Operador en Kubernetes | Entrenar | Inferencia | Estado |
|---|---|---|---|---|---|
| NVIDIA L4 / A100 | GCP y otras | GPU Operator | Sí | Sí | Vía principal |
| AMD MI300X | AMD Developer Cloud | AMD GPU Operator | Sí | Sí | En prueba |
| Qualcomm Cloud AI 100 | AWS (instancias DL2q) | Poco común, por investigar | No | Sí | Por investigar |

Los datos de otros chips son de memoria. Verifica precio y soporte antes de decidir.

Criterio para sumar un chip, con números:
1. Costo por hora.
2. Pasos para instalar.
3. Tokens por segundo en vLLM u otro motor.
4. Existe operador o plugin para Kubernetes.

Diseño: cada vía vive en su carpeta de Terraform. El túnel (Tailscale) y las cuotas son iguales para todas.

## 13. Estado de GCP (2026-12-26)

- Proyecto: `gpu-course-mercadoalex-26`, con su propia cuenta de facturación.
- Cuotas en `us-central1`: CPUs 200, L4 1 (normal y spot), A100 0.
- Pedidas el 2026-12-26 (pendientes): A100 spot = 1 (`a100-spot-uscentral1`) y A100 normal = 1 (`a100-ondemand-uscentral1`).
- Ver el estado: `gcloud beta quotas preferences describe a100-spot-uscentral1 --project=gpu-course-mercadoalex-26`. Cuando `grantedValue` pase de 0 a 1, se aprobó.
- Pendiente: `gcloud auth application-default login` antes de usar Terraform (las credenciales ADC caducaron).

## 14. Prueba real A100 + MIG (2026-12-26)

- Cuotas aprobadas: A100 spot = 1 y `GPUS-ALL-REGIONS` = 1 (pedir 2 fue negado; pedir 1 pasó).
- VM `a2-highgpu-1g` spot en `us-central1-a`, TTL 1 h, creada con `terraform/gpu-student-vm`.
- Driver 595.112.07 (CUDA 13.2). El driver `--gpgpu` no trae `nvidia-smi`: hay que instalar `nvidia-utils-595-server` y reiniciar una vez.
- MIG: `nvidia-smi -i 0 -mig 1` queda pendiente; `--gpu-reset` no se permite en GCP; hay que reiniciar la VM.
- Después del reinicio: MIG `Enabled` y 7 instancias `1g.5gb` creadas con `nvidia-smi mig -cgi 19,19,19,19,19,19,19 -C`.
- Tailscale: la primera llave dio `invalid key`. El script ya no se detiene si falla la llave.
- Conclusión: MIG por alumno en A100 spot es viable. Una imagen pre-horneada debe traer driver, `nvidia-smi` y MIG ya activo para ahorrar los 2 reinicios.
- Punta a punta OK: lab de Iximiuz -> Tailscale (relevo DERP `ord`, 18 ms) -> VM A100 -> k3s v1.37.4. `kubectl --kubeconfig ~/.kube/gpu.yaml get nodes` desde el lab muestra `gpu-student-alex Ready`.
- El kubeconfig se trae por el túnel con `tailscale ssh` (sin copiar y pegar). Tailscale SSH pide una confirmación en el navegador (modo check).
- Falta: GPU Operator con MIG en k3s, para que Kubernetes anuncie `nvidia.com/mig-1g.5gb`.

## 15. Aislamiento entre alumnos (2026-12-26)

- Tailscale: etiquetas `tag:stu-NOMBRE-lab` y `tag:stu-NOMBRE-gpu`. Regla: lab → su gpu, puertos 22 y 6443. Lo demás bloqueado. Scripts en `tailscale/`.
- Google Cloud: red propia `gpu-students` sin regla interna (`terraform/gpu-network/`). Las VMs no se ven entre sí.
- `new-student.sh` crea etiquetas, reglas, 2 llaves y la VM. `remove-student.sh` lo borra todo.
- Regla `default-allow-internal` de la red `default` borrada el 2026-12-26.
- Falta: probar con 2 alumnos de prueba que uno no ve al otro.

## 16. Cómo entra cada alumno: modos A, B y C (decisión 2026-12-26)

Hoy Google Cloud no sabe solo qué alumno abrió su lab. Alguien tiene que avisar. Hay tres formas, de más simple a más automática.

| Modo | Quién avisa | Qué pega el alumno | Costo extra | Estado |
|---|---|---|---|---|
| A. Manual | El autor corre `tailscale/new-student.sh` | La llave del lab | 0 USD | **En uso ahora** |
| B. Código por correo | Un broker en Cloud Run | Un código que le llega por correo | Casi 0 USD (capa gratis) | Más adelante |
| C. Identidad de Iximiuz | Un broker, con un token firmado por Iximiuz | Nada | Casi 0 USD | Necesita a Iximiuz |

### Modo A: manual (ahora)

1. El autor corre `./new-student.sh NOMBRE 3` antes de la sesión.
2. El script crea etiquetas, reglas, 2 llaves y la VM.
3. El autor manda la llave del lab al alumno en privado.
4. El alumno corre `gpu-join` en su lab.
5. Al terminar, `./remove-student.sh NOMBRE`.

Consideraciones:
- Sirve para grupos chicos y sesiones con hora fija.
- El autor debe estar presente para crear y borrar.
- La llave del lab dura 1 día y sirve una vez. Si el alumno tarda más, hay que crear otra.
- La VM se borra sola a las N horas, aunque el autor olvide borrarla.
- Riesgo: un error de dedo en el nombre crea un alumno nuevo. Revisar `students.txt`.

### Modo B: código por correo (siguiente paso)

1. El alumno compra el curso.
2. Le llega por correo un código con horas de GPU (por ejemplo 6 h).
3. En su lab corre `gpu-join` y pega el código.
4. `gpu-join` manda el código al broker (Cloud Run).
5. El broker revisa el código y las horas que quedan.
6. El broker crea la VM y las 2 llaves, y devuelve solo la llave del lab.
7. El broker resta las horas usadas.

Piezas que hay que construir:
- Broker en Cloud Run (llama a la API de Compute y a la API de Tailscale).
- Tabla de códigos en Firestore: código, horas, horas usadas, VM activa.
- Envío del correo al vender el curso.
- `gpu-join` con opción de código.

Consideraciones:
- Costo: Cloud Run y Firestore caben en la capa gratis para este tamaño. Lo caro sigue siendo la GPU.
- Un código se puede prestar. Por eso: 1 VM a la vez por código, tope de horas y caducidad del código.
- El token de API de Tailscale y la cuenta de servicio de GCP viven solo en el broker (Secret Manager), nunca en el lab.
- El broker debe limitar llamadas (para que nadie pruebe códigos al azar).
- Guardar lo mínimo: código, horas y correo. Nada más.

### Modo C: identidad de Iximiuz (más adelante)

- Igual que B, pero en lugar del código, el lab da un token firmado por Iximiuz con el ID del usuario.
- El alumno no pega nada y no puede prestar su acceso.
- Depende de que Iximiuz lo ofrezca. Está como pregunta 7 en `TAILSCALE-TUNNEL-PROPOSAL.md`.
- Toma más tiempo porque requiere la validación y el trabajo de Iximiuz.

### Orden

1. Ahora: modo A.
2. Cuando haya alumnos que paguen: modo B.
3. Si Iximiuz ofrece identidad: modo C, reutilizando el broker de B.

## 17. Curso privado de 1 semana: tope de horas y costo por alumno (borrador)

Sí hay que poner un tope por día. Controla el gasto, deja estimar el precio y reparte la cuota de GPU.

| Día | Módulos | GPU | Tope por alumno |
|---|---|---|---|
| 1 | 1 y 2 | No (KWOK) | 0 h |
| 2 | 3 | No (simulado) | 0 h |
| 3 | 4 y 5 | No (simulado) | 0 h |
| 4 | 6: GPU Operator + MIG | A100 | 3 h |
| 5 | 7 vLLM + 8 capstone | L4 | 4 h |

Total: hasta 3 h de A100 y 4 h de L4 por alumno.

Costo estimado por alumno (precios aproximados, revisar en la calculadora de GCP):

| Caso | A100 (3 h) | L4 (4 h) | Total |
|---|---|---|---|
| Spot | 3 a 6 USD | 1 a 2 USD | 4 a 8 USD |
| Normal (sin spot) | unos 11 USD | unos 3 USD | unos 14 USD |

Para el precio: reservar unos 20 USD de GPU por alumno. Cubre el caso sin spot y un margen.

Cómo se cumple el tope:
- Modo A: el instructor crea la VM con `ttl_hours` igual al tope del día. La VM se borra sola.
- Modo B: el broker suma las horas por código y por día, y no crea VM si ya se pasó.

Cuota: con N alumnos a la vez se necesitan N GPUs (`GPUS-ALL-REGIONS`, A100 spot y L4). Hoy hay 1. Pedir más una semana antes del curso. Plan B: turnos (la mitad del grupo a la vez).

## 18. Límites contra abuso (borrador)

Caso: un alumno quiere usar la GPU 24 h los 5 días. Sin límites serían 120 h de A100: de 120 a 240 USD en spot, unos 450 USD sin spot.

Capas de límite, de más fuerte a más suave:

| # | Límite | Cómo | Quién lo puede saltar |
|---|---|---|---|
| 1 | El alumno no tiene acceso a GCP | Solo el instructor (o el broker) crea VMs. La VM no lleva cuenta de servicio. | Nadie |
| 2 | La VM muere sola | `max_run_duration` + `DELETE` = tope del día | Nadie (ni con root en la VM) |
| 3 | Una VM por alumno a la vez | Modo A: el instructor. Modo B: el broker revisa antes de crear. | Nadie |
| 4 | Tope por día y por semana | Modo A: el instructor lleva la cuenta. Modo B: el broker suma horas. | Solo el instructor |
| 5 | Apagado por inactividad | Un timer en la VM la apaga si la GPU está al 0 % por 30 min | Nadie |
| 6 | Cuota de GCP | `GPUS-ALL-REGIONS` = número de alumnos | Solo Google |
| 7 | Alerta de presupuesto | Correo al 50 %, 90 % y 100 %. Opcional: apagar todo al 100 %. | Nadie |

Topes sugeridos:

| Tope | Valor |
|---|---|
| Por sesión (VM) | 3 h A100 o 4 h L4 |
| Por día | 4 h |
| Por curso | 8 h (3 A100 + 4 L4 + 1 de reserva) |
| Extra | Solo si el instructor lo da |

Efecto en el costo: con los topes, el peor caso por alumno es 8 h, unos 10 USD en spot o 20 USD sin spot. La reserva de 20 USD por alumno (sección 17) cubre el peor caso. El promedio real será menor, porque no todos usan el tope.

Uso indebido dentro de la VM (por ejemplo minar criptomonedas): no se puede bloquear del todo, porque la VM necesita salir a internet para bajar imágenes y modelos. Se controla con los topes de tiempo, las métricas de DCGM y las reglas del curso.

Hecho (2026-12-26): tope por VM de 1 a 4 h (validación en Terraform), 4 h por día y 8 h por curso (`tailscale/new-student.sh`, registro en `tailscale/hours.log`, fuera de git), y 1 VM por alumno a la vez. `--extra` deja al instructor pasar el tope a propósito. Se cuenta el TTL completo.

Escrito (2026-12-26), falta probar en VM real: apagado por inactividad (`gpu-idle.timer`: lab desconectado y GPU al 0 % por 20 min, con 30 min de gracia tras arrancar) y VM sin cuenta de servicio (comentado en `main.tf`; revisar con `gcloud compute instances describe ... --format="value(serviceAccounts)"`).

## 19. Minería y uso fuera del curso (borrador)

### ¿Cuesta más si mina?

- La GPU se cobra por hora de VM, no por uso. Minar no sube el precio por hora.
- Sí gasta más horas: el apagado por inactividad no se activa si la GPU está ocupada. Por eso el tope de horas es el límite real.
- El riesgo grande es otro: Google Cloud prohíbe minar sin su permiso por escrito. Si lo detecta, puede suspender el proyecto o la cuenta de facturación. Eso tira el curso de todos los alumnos.

### Cómo limitarlo

| Capa | Medida | Fuerza | Estado |
|---|---|---|---|
| Reglas | Reglas de uso al inicio del curso, con cancelación | Media | Hecho (`course-1/index.md`) |
| Tiempo | Tope por VM, día y curso | Alta | Hecho en modo A (TTL 1-4 h en Terraform; 4 h/día y 8 h/curso en `new-student.sh` con `hours.log`) |
| Sin root | El alumno no tiene `sudo`. MIG se cambia con la etiqueta del nodo (`nvidia.com/mig.config`), que aplica el MIG Manager del GPU Operator. | Alta | Pendiente |
| Solo imágenes del curso | Política de admisión (ValidatingAdmissionPolicy) que el alumno no puede borrar: solo imágenes de una lista, sin pods privilegiados. | Alta | Pendiente |
| Red | Bloquear salida a puertos típicos de minería (3333, 4444, 5555, 7777, 14444…) | Baja (se puede usar 443) | Pendiente |
| Detección | Lista de procesos en la GPU y métricas de DCGM, enviadas fuera de la VM | Media | Pendiente |
| Detección | Registros de flujo de la VPC (VPC Flow Logs), que el alumno no puede borrar | Media | Pendiente |

Nota: si el alumno es root o cluster-admin, puede apagar cualquier vigilancia dentro de la VM. Por eso lo más fuerte es quitarle root y dejarle solo lo que la lección necesita.

### Orden sugerido

1. Piloto: reglas de uso + topes de tiempo + revisar a mano.
2. Antes de vender en grande: alumno sin root, solo imágenes del curso, registros de flujo.

## 20. Quitar root al alumno sin romper las lecciones (análisis)

Hoy el alumno entra por SSH como `student`, con `sudo` total, y usa el kubeconfig de admin de k3s. Eso le da todo: root en la VM, cluster-admin y la GPU para lo que quiera.

Ojo: en la VM, cualquier usuario (aunque no sea root) puede usar la GPU, porque `/dev/nvidia*` se abre para todos. Por eso no basta quitar `sudo`: hay que **quitar el shell en la VM**. El alumno solo necesita `kubectl`.

### Qué necesita cada lección y cómo se hace sin root

| Lección | Hoy (con root) | Sin root ni shell |
|---|---|---|
| Ver la GPU | `nvidia-smi` en la VM | `kubectl exec` a un pod con GPU, o un Job que corre `nvidia-smi` |
| Activar modo MIG | `sudo nvidia-smi -mig 1` + reinicio | Lo hace el arranque de la VM (root, antes del alumno), junto con el reinicio del driver. La lección muestra el estado y explica el paso. |
| Crear las 7 partes MIG | `sudo nvidia-smi mig -cgi ...` | Etiqueta del nodo `nvidia.com/mig.config=all-1g.5gb`. La aplica el MIG Manager del GPU Operator. Así se hace en producción. |
| Instalar el GPU Operator | `helm install` como cluster-admin | Objeto `HelmChart` de k3s (su helm-controller lo instala). Una política solo deja charts de una lista (NVIDIA, Kueue). |
| Instalar Kueue (capstone) | `helm install` | Igual: `HelmChart` con lista permitida. Luego el alumno crea ClusterQueue y ResourceFlavor (permitidos en su rol). |
| Desplegar vLLM | `kubectl` | Igual, en su namespace, con Pod Security `baseline`. |
| Bajar modelos | Internet | Modelos ya guardados en la imagen de la VM, montados de solo lectura. |
| Bajar imágenes | Internet | Imágenes ya bajadas en la imagen de la VM (como el rootfs de HAMi), con lista permitida. |
| Kubeconfig | El de admin, por SSH | Token de una cuenta de servicio con rol limitado. La VM lo sirve solo por el túnel. |

### Qué controla cada pieza

| Pieza | Bloquea |
|---|---|
| Sin SSH (ACL de Tailscale: solo tcp 6443 y el puerto del kubeconfig) | Shell en la VM y uso directo de la GPU |
| Rol limitado en vez de cluster-admin | Borrar políticas, tocar `kube-system`, crear pods privilegiados |
| Pod Security `baseline` en el namespace del alumno | Pods privilegiados, `hostPath`, red del host |
| ValidatingAdmissionPolicy (el alumno no la puede borrar) | Imágenes fuera de la lista, charts fuera de la lista, cambios al nodo que no sean la etiqueta de MIG |
| NetworkPolicy: pods del alumno sin salida a internet | Conectarse a un pool de minería o bajar programas |

La última es la más fuerte contra la minería: sin salida a internet, minar no sirve.

### Cómo cambia la experiencia

- Casi todo queda igual: el alumno trabaja con `kubectl`, como en el resto del curso.
- Cambia: no corre `helm install` ni `nvidia-smi -mig` a mano. Usa `HelmChart` y la etiqueta de MIG. Es más cercano a GitOps y a cómo trabaja un equipo de plataforma.
- Se pierde: ver el reinicio de MIG en vivo. Se compensa con texto y una captura en la lección.

### Riesgos que quedan

- El helm-controller instala con permisos de admin. Unos `values` del chart podrían pedir imágenes raras. La lista de imágenes para TODOS los pods del clúster lo frena.
- El host de la VM sí sale a internet (Tailscale lo necesita). El alumno no tiene shell ahí.
- Todo esto hay que probarlo en una VM: MIG Manager en k3s, `HelmChart` con lista, y las políticas.

### Orden sugerido

1. Imagen de VM pre-horneada: driver, MIG activo, imágenes y modelos ya bajados.
2. Rol limitado + Pod Security + políticas de admisión + NetworkPolicy.
3. Quitar SSH del alumno y servir su kubeconfig por el túnel.
4. Reescribir las lecciones 6.2 y 6.3 con `HelmChart` y la etiqueta de MIG.
5. Probar todo en una VM A100 spot de 1 hora.

## 21. Prueba de aislamiento entre alumnos (2026-12-26): OK

Prueba gratis, sin VMs, con 2 labs de Iximiuz y `new-student.sh --no-vm`.

| Paso | Lab A | Lab B | Resultado |
|---|---|---|---|
| 1 | `tag:stu-ana-gpu` | `tag:stu-ana-lab` | Lab B ve a Lab A; tcp 22 `ABIERTO` |
| 2 | `tag:stu-beto-gpu` | `tag:stu-ana-lab` | Lab B ya no ve a Lab A; tcp 22 `BLOQUEADO` |

Conclusión: las reglas de Tailscale aíslan a un alumno de otro. Un alumno ni siquiera ve en `tailscale status` los equipos de otros.

Lecciones:
- Los 2 labs tienen el mismo prompt (`laborant@dev-machine`). Fácil confundirlos.
- Pegar el token `tskey-api-` donde va una llave `tskey-auth-` da `key cannot be used for node auth`. Pegar texto de más da `401` o `PROTOCOL_ERROR`. Los scripts ya revisan el token antes de usarlo.

## 22. Imagen pre-horneada de la VM (2026-12-26)

- Packer en `image/` (`gpu-vm.pkr.hcl`, `provision.sh`). Constructora sin GPU (`e2-standard-4`), por IAP, en la red `gpu-students`. Familia `gpu-course-vm`.
- Trae: driver 595 server open + `nvidia-smi`, container toolkit, Tailscale, jq, helm, k3s con imágenes airgap, chart e imágenes del GPU Operator, imagen CUDA base. vLLM opcional.
- El arranque (`startup.sh`) se salta lo ya instalado y activa MIG con un reinicio automático (variable `enable_mig`, en A100/H100).
- `new-student.sh` usa la familia si existe.
- Costo: unos 0.10 USD por construcción y unos 1 USD al mes por guardarla.
- Estado: construida el 2026-12-26 (`gpu-course-vm-1798320592`, 8 min 52 s). Falta probarla en una A100 (junto con apagado por inactividad y VM sin cuenta de servicio).

## 23. Prueba de la imagen pre-horneada en A100 (2026-12-26, noche)

| Revisión | Resultado |
|---|---|
| `new-student.sh prueba 1` con la imagen `gpu-course-vm-1798320592` | VM creada |
| Arranque | k3s arriba en unos 3 min (antes unos 10 min y 2 reinicios a mano) |
| MIG | `MIG mode: Enabled` solo, con un reinicio automático |
| `gpu-join` desde un lab | Encontró la VM y trajo el kubeconfig solo |
| `kubectl get nodes` desde el lab | `gpu-student-prueba Ready` |
| Cuenta de servicio de la VM | Vacía |
| RuntimeClass `nvidia` en k3s | Sí (k3s encontró el container toolkit) |
| Imágenes de `nvcr.io` ya cargadas | 8 |
| Apagado por inactividad | **Falló.** Con MIG activo, `nvidia-smi` da `[N/A]` en uso de GPU y el script lo tomó como "ocupada". El reloj de 1 h la borró a las 02:24 UTC (registros: solo `insert` y `deferredDelete`). Arreglado: ahora cuenta procesos en la GPU y solo números. Falta volver a probar. |

## 24. Modo restringido del alumno (escrito 2026-12-26, sin probar)

Se elige con el archivo `tailscale/mode` (`admin` o `restricted`). Hoy dice `admin`.

| Pieza | admin (hoy) | restricted |
|---|---|---|
| Shell en la VM | Tailscale SSH como `student`, con `sudo` | Ninguno. No existe el usuario `student` |
| Kubeconfig | Admin de k3s, por SSH | Token de la cuenta de servicio `student:student`, servido en `http://IP-tailscale:8080/kubeconfig` |
| Puertos en el ACL | 22, 6443, 8080 | 6443, 8080 |
| Permisos en Kubernetes | Todo | Namespace `student` + leer todo + `HelmChart` permitidos + etiqueta MIG + objetos de Kueue |
| Pods privilegiados | Sí | No (Pod Security `baseline`) |
| Imágenes | Cualquiera | Solo `nvcr.io/nvidia/`, `registry.k8s.io/`, `rancher/`, `vllm/vllm-openai` (todo el clúster) |
| Internet desde pods del alumno | Sí | No (NetworkPolicy; solo DNS y su namespace) |

Archivos: `terraform/gpu-student-vm/restricted.yaml` (RBAC, NetworkPolicy, 3 ValidatingAdmissionPolicy), `startup.sh`, `tailscale/build-policy.sh`, `rootfs/gpu-join` (prueba primero el puerto 8080, luego SSH).

Riesgos y pendientes:
- Políticas y RBAC probados el 2026-12-26 en el KWOK del lab (Kubernetes v1.31.3) con `test-restricted.sh`: 15 de 15 pasan (imágenes, Pod Security, RBAC, HelmChart, etiqueta MIG). Ojo: un "rechazo" cuenta como bien con cualquier error; falta revisar el motivo exacto. Falta probarlo en la VM real (red sin internet, token, puerto 8080).
- Sin internet en pods: vLLM necesita el modelo ya guardado en la VM. Falta para el módulo 7.
- El token dura 24 h; la VM muere antes.
- Las lecciones 6.2 y 6.3 hay que reescribirlas para `HelmChart` y la etiqueta de MIG.
