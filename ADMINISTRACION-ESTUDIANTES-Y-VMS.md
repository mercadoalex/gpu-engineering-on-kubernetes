# Administración de estudiantes y VMs con GPU

Guía para el instructor. Explica cómo dar a cada alumno su VM con GPU, cómo se conecta desde Iximiuz, cómo se controlan las horas y cómo limpiar todo.

Modo actual: **modo A (manual)**. El instructor crea y borra todo desde su Mac. No hay broker.

Última revisión: 2026-12-26.

---

## 1. Mapa rápido

```
Lab de Iximiuz (alumno)  --Tailscale-->  VM con GPU en GCP (alumno)
   gpu-join                                 k3s + driver NVIDIA + MIG
```

| Pieza | Qué es | Dónde vive |
|---|---|---|
| Lab de Iximiuz | El playground del curso. El alumno trabaja ahí. | iximiuz Labs |
| Tailscale | Túnel privado entre el lab y la VM. No abre puertos a internet. | Cuenta Tailscale de `mercadoalex@gmail.com` |
| VM del alumno | Una VM con 1 GPU (A100 spot), con k3s (Kubernetes ligero). Se borra sola. | Proyecto GCP `gpu-course-mercadoalex-26` |
| Red `gpu-students` | Red privada de GCP para las VMs. Sin regla interna: una VM no ve a otra. | Mismo proyecto |
| Reglas (ACL) de Tailscale | Cada lab solo llega a su propia VM. | Cuenta Tailscale |
| `new-student.sh` | Crea reglas, llaves y la VM de un alumno. Revisa los topes de horas. | `tailscale/` en el repo |
| `remove-student.sh` | Borra la VM y las reglas de un alumno. | `tailscale/` en el repo |
| `hours.log` | Registro de horas por alumno. | `tailscale/hours.log` (solo en tu Mac, fuera de git) |

Carpeta del repo en tu Mac:

`/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab`

Repo en GitHub: [mercadoalex/gpu-engineering-on-kubernetes](https://github.com/mercadoalex/gpu-engineering-on-kubernetes)

---

## 2. Cuentas y datos fijos

| Dato | Valor |
|---|---|
| Proyecto GCP | `gpu-course-mercadoalex-26` (nombre: "GPU K8s Course on Iximiuz") |
| Cuenta de facturación | `018A57-3C7326-97CBE3` ("GPU course on Iximuz"), solo para este curso |
| Región / zona | `us-central1` / `us-central1-a` |
| Tipo de VM A100 | `a2-highgpu-1g` (1 x A100 40 GB), spot |
| Correo para cuotas | `alex.market@kmmx.mx` |
| Tailscale | cuenta `mercadoalex@gmail.com` |

Cuotas aprobadas al 2026-12-26 (en `us-central1`):

| Cuota | Valor |
|---|---|
| `PREEMPTIBLE-NVIDIA-A100-GPUS` (A100 spot) | 1 |
| `NVIDIA-A100-GPUS` (A100 normal) | pedida, revisar |
| `GPUS-ALL-REGIONS` (tope global de GPUs) | 1 |
| `NVIDIA_L4_GPUS` | 1 |
| CPUs | 200 |

Con cuota 1, **solo 1 alumno puede tener VM a la vez**. Para un grupo hay que pedir más (ver sección 5).

---

## 3. Herramientas en tu Mac

Ya instaladas: `gcloud`, `terraform`, `kubectl`, `jq`, `curl`.

Si un comando de `gcloud` dice que no hay cuenta activa o `invalid_grant`, vuelve a entrar:

```
gcloud auth login
```

```
gcloud auth application-default login
```

```
gcloud auth application-default set-quota-project gpu-course-mercadoalex-26
```

```
gcloud config set project gpu-course-mercadoalex-26
```

El primero es para los comandos `gcloud`. Los otros tres son para Terraform.

---

## 4. Preparación única (una sola vez por proyecto)

### 4.1 Crear la red privada `gpu-students`

**Importante:** las VMs de alumnos usan esta red. Si no existe, `new-student.sh` falla.

Estado: **creada el 2026-12-26** (`subnetwork = gpu-students-us-central1`). No hay que repetirlo.

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/terraform/gpu-network" && terraform init && terraform apply -var project_id=gpu-course-mercadoalex-26
```

Escribe `yes`. Crea: la red, la subred `gpu-students-us-central1` (10.50.0.0/24) y una regla que solo deja SSH desde Google IAP (para ti, para depurar).

Ya se borró la regla `default-allow-internal` de la red `default` (2026-12-26).

### 4.2 Crear el token de API de Tailscale

1. Abre [Tailscale, llaves](https://login.tailscale.com/admin/settings/keys).
2. Pulsa **Generate access token** (no "auth key").
3. Descripción: `gpu-course-admin`. Caducidad: la más corta que te sirva (por ejemplo 7 días o 30 días).
4. Copia el token. Empieza con `tskey-api-`.
5. Guárdalo en tu gestor de contraseñas. **Nunca** en el repo, en un chat o en un correo.

Los scripts lo piden oculto cada vez. Si quieres no escribirlo en cada comando, en la misma terminal:

```
read -r -s "TS_API_KEY?Token de Tailscale: "; export TS_API_KEY
```

(Esa forma de `read` es para zsh, la terminal de tu Mac.)

### 4.3 Saber qué hace la política de Tailscale

`tailscale/build-policy.sh --apply` **reemplaza toda la política** de tu red de Tailscale. La regla de fábrica (todos con todos) desaparece.

Lo que queda:

| Desde | Hacia | Permitido |
|---|---|---|
| `tag:stu-ana-lab` (lab de Ana) | `tag:stu-ana-gpu` (VM de Ana) | tcp 22 (Tailscale SSH) y 6443 (Kubernetes) |
| `tag:stu-ana-lab` | VM de cualquier otro alumno | Nada |
| VM de un alumno | Cualquier equipo | Nada |
| Admins de la red (tú) | Todo | Todo |
| Tus equipos personales | Tus equipos personales | SSH con confirmación |

Para ver la política sin aplicarla:

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale" && ./build-policy.sh
```

---

## 5. Antes de cada curso (una semana antes)

1. **Cuotas para el grupo.** Con N alumnos a la vez, pide N en `GPUS-ALL-REGIONS` y en A100 spot. Ejemplo para 5 alumnos:

```
gcloud beta quotas preferences update gpus-all-regions --project=gpu-course-mercadoalex-26 --service=compute.googleapis.com --quota-id=GPUS-ALL-REGIONS-per-project --preferred-value=5 --email=alex.market@kmmx.mx --justification="Private GPU operations course on Kubernetes. Up to 5 short-lived spot VMs at the same time."
```

```
gcloud beta quotas preferences update a100-spot-uscentral1 --project=gpu-course-mercadoalex-26 --service=compute.googleapis.com --quota-id=PREEMPTIBLE-NVIDIA-A100-GPUS-per-project-region --preferred-value=5 --dimensions=region=us-central1 --email=alex.market@kmmx.mx --justification="Private GPU operations course on Kubernetes. Up to 5 short-lived spot VMs at the same time."
```

Revisa el estado (repite cada rato):

```
gcloud beta quotas preferences describe gpus-all-regions --project=gpu-course-mercadoalex-26 --format="value(quotaConfig.grantedValue,quotaConfig.stateDetail)"
```

Si Google niega un número grande, pide uno más chico. El 2026-12-26 negó 2 y aprobó 1. Si no alcanza, el grupo trabaja **por turnos**.

2. **Presupuesto.** Pon una alerta de presupuesto en la cuenta de facturación `018A57-3C7326-97CBE3`: [Facturación, presupuestos](https://console.cloud.google.com/billing/018A57-3C7326-97CBE3/budgets). Sugerido: 20 USD por alumno, alertas al 50 %, 90 % y 100 %.

3. **Limpia `hours.log`** si es un curso nuevo (sección 7.4).

4. **Imagen de la VM (pre-horneada).** Si no existe la familia `gpu-course-vm` o quieres versiones nuevas, constrúyela (ver `image/README.md`):

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/image" && packer init . && packer build .
```

   Para el modo restringido y la lección 7.4, el modelo (Qwen2-7B-Instruct, unos 15.2 GB) puede ir en la imagen (`packer build -var with_model=true .`, imagen unos 15 GB más grande) o bajarse al arrancar cada VM (sin costo extra de imagen, pero la VM tarda más en tenerlo). Ver `AUTOR-LECCION-7.4-MFU.md`, sección 10.

5. **Imagen del lab.** Si cambió el `rootfs/Dockerfile`, reconstruye y publica la imagen del playground (`make build`, `make push`).

6. **Prueba en seco** con tu nombre: crea un alumno `prueba` de 1 hora, entra desde un lab y bórralo (sección 6).

---

## 6. Día a día: un alumno

### 6.1 Crear la VM del alumno

En tu **Mac**:

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale" && ./new-student.sh ana 3
```

- `ana`: nombre del alumno. Solo minúsculas, números y guiones, de 2 a 20 letras. **Usa siempre el mismo nombre** para el mismo alumno, o los topes no se suman.
- `3`: horas de vida de la VM (de 1 a 4).

Qué hace, en orden:

1. Revisa los topes en `hours.log`. Si se pasa, se detiene **sin crear ni cobrar nada**.
2. Revisa que el alumno no tenga ya una VM.
3. Pide el token de Tailscale (oculto), si no está en la terminal.
4. Agrega a `ana` a `students.txt` y aplica la política de Tailscale.
5. Crea 2 llaves de un solo uso, que caducan en 1 día: una para la VM y otra para el lab.
6. Crea la VM con Terraform, en su propio workspace (`ana`). Así una VM no borra a otra.
7. Anota `fecha ana 3` en `hours.log`.
8. Muestra la **llave del lab** (`tskey-auth-...`).

Con la imagen pre-horneada, la VM tarda pocos minutos (en A100 reinicia una vez para activar MIG). Sin ella, unos 10 minutos y 2 reinicios. El script dice cuál usa.

### 6.2 Entregar la llave

- Manda la llave del lab al alumno **en privado** (mensaje directo, no un grupo).
- Sirve una sola vez y caduca en 1 día.
- Si el alumno la pierde, borra al alumno y créalo de nuevo (sección 6.5). Eso gasta horas de su tope; usa `--extra` si no fue su culpa.

### 6.3 Lo que hace el alumno

En su lab de Iximiuz:

```
gpu-join
```

1. Pega su llave (no se ve al pegar).
2. `gpu-join` espera a que su VM esté lista (hasta unos 15 minutos).
3. Trae el kubeconfig por el túnel a `~/.kube/gpu.yaml`.
4. Prueba:

```
kubectl --kubeconfig ~/.kube/gpu.yaml get nodes
```

Debe salir `gpu-student-ana   Ready`.

Nota: `gpu-join` existe solo en la imagen nueva del lab. En un lab viejo, hay que instalar Tailscale a mano (sección 9).

### 6.4 Revisar cómo va una VM

Estado:

```
gcloud compute instances describe gpu-student-ana --zone=us-central1-a --project=gpu-course-mercadoalex-26 --format="value(status)"
```

Avance del arranque:

```
gcloud compute instances get-serial-port-output gpu-student-ana --zone=us-central1-a --project=gpu-course-mercadoalex-26 | grep -i -E "startup-script|tailscale|k3s|READY|FAILED|error" | tail -20
```

Entrar a la VM para depurar (como admin, por Google IAP):

```
gcloud compute ssh gpu-student-ana --zone=us-central1-a --project=gpu-course-mercadoalex-26 --tunnel-through-iap
```

Dentro de la VM, el registro del arranque está en `/var/log/gpu-startup.log`.

### 6.5 Borrar al alumno

Al terminar la sesión (o si hay que repetir):

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale" && ./remove-student.sh ana
```

1. Destruye la VM (si ya se borró sola, solo limpia el estado).
2. Borra el workspace `ana` de Terraform.
3. Quita a `ana` de `students.txt` y aplica la política: sus etiquetas y reglas desaparecen.

**No** borra sus horas de `hours.log`. Sus horas siguen contando para el tope del curso.

Si la VM se borró sola por tiempo, igual corre `remove-student.sh` antes de crearle otra. Si no, `new-student.sh` dice que ya tiene VM.

---

## 7. Topes de horas

### 7.1 Valores

| Tope | Valor | Dónde se cumple |
|---|---|---|
| Por VM | 1 a 4 h | Terraform no acepta otro valor (`ttl_hours`) |
| Por día | 4 h | `new-student.sh` |
| Por curso | 8 h | `new-student.sh` |
| VMs a la vez | 1 por alumno | `new-student.sh` |
| Vida real de la VM | igual al TTL | Google la borra (`max_run_duration` + `DELETE`). Nadie lo puede cambiar desde la VM, ni con root. |
| Apagado por inactividad | 20 min | Si el lab del alumno está desconectado Y la GPU al 0 % por 20 min, la VM se apaga. No cuenta los primeros 30 min tras arrancar. |

Los valores están arriba en `tailscale/new-student.sh` (`MAX_PER_VM`, `MAX_PER_DAY`, `MAX_PER_COURSE`).

Se cuenta **el TTL completo**, aunque el alumno termine antes.

Una VM apagada por inactividad queda en estado `TERMINATED`. Ya no cobra GPU ni CPU, solo el disco (centavos por hora). Bórrala con `remove-student.sh`. El reloj de Google (`max_run_duration`) no corre mientras está apagada.

Ver si una VM se apagó por inactividad (como admin, dentro de la VM): `journalctl -t gpu-idle`.

### 7.2 Pasar el tope a propósito

Solo si tú lo decides (por ejemplo, Google quitó la VM spot a mitad de la sesión):

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale" && ./new-student.sh ana 2 --extra
```

Queda anotado con la palabra `extra` en `hours.log`.

### 7.3 Ver las horas

```
cat "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale/hours.log"
```

Formato de cada línea: `fecha alumno horas [extra]`.

Total por alumno:

```
awk '{s[$2]+=$3} END {for (n in s) print n, s[n] " h"}' "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale/hours.log"
```

### 7.4 Empezar un curso nuevo

Guarda el registro viejo con otro nombre (no lo borres):

```
mv "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale/hours.log" "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale/hours-2026-12.log"
```

### 7.5 Reglas para que los topes sirvan

- Crea y borra alumnos **solo** con `new-student.sh` y `remove-student.sh`.
- Hazlo **solo desde tu Mac**. El registro vive ahí.
- No uses `terraform apply` a mano para alumnos.
- Si se pierde `hours.log`, los topes vuelven a 0. Google guarda cada VM creada en sus registros de auditoría (Audit Logs) por 400 días; de ahí se pueden recontar.

---

## 8. Emergencias

### 8.1 Apagar todas las VMs del curso ya

Lista:

```
gcloud compute instances list --project=gpu-course-mercadoalex-26 --filter="labels.course=gpu-k8s" --format="table(name,zone.basename(),status,labels.student)"
```

Borra una por una, con su nombre real. Ejemplo:

```
gcloud compute instances delete gpu-student-ana --zone=us-central1-a --project=gpu-course-mercadoalex-26 --quiet
```

Después, para cada alumno borrado, corre `remove-student.sh` para limpiar Terraform y Tailscale.

### 8.2 Sacar a un alumno ya (por abuso)

1. Borra su VM (8.1).
2. En [Tailscale, máquinas](https://login.tailscale.com/admin/machines), busca su lab y su VM (etiquetas `stu-NOMBRE-...`) y pulsa **Remove**.
3. Corre `./remove-student.sh NOMBRE`.
4. No lo vuelvas a crear.
5. Revisa las reglas del curso (`course-1/index.md`, sección "Real GPU fair-use rules") y aplica la sanción.

### 8.3 Se filtró una llave o el token

- Llave de alumno (`tskey-auth-`): en [Tailscale, llaves](https://login.tailscale.com/admin/settings/keys), pulsa **Revoke**. Crea al alumno de nuevo.
- Token de API (`tskey-api-`): revócalo en la misma página y crea otro. Con ese token se puede cambiar toda tu red de Tailscale.

### 8.4 Gasto raro en la factura

1. Lista las VMs (8.1). Borra las que no deberían existir.
2. Revisa [Facturación, informes](https://console.cloud.google.com/billing/018A57-3C7326-97CBE3/reports) filtrando por el proyecto.
3. Revisa que no queden discos sueltos:

```
gcloud compute disks list --project=gpu-course-mercadoalex-26
```

---

## 9. Problemas conocidos y su arreglo

| Síntoma | Causa | Arreglo |
|---|---|---|
| `read: -p: no coprocess` | En zsh (tu Mac), `read -p` no existe. | Usa `read -r -s "VAR?Texto: "`. Los scripts del repo corren en bash y sí usan `-p`. |
| `failed to connect to local tailscaled` | El servicio de Tailscale no arrancó. | `sudo systemctl start tailscaled`. La imagen nueva y `gpu-join` ya lo arrancan. |
| `invalid key: unable to validate API key` | La llave estaba mal copiada, ya usada o vencida. | Crea otra llave (`tskey-auth-...`). El arranque ya no se detiene por esto. |
| `Quota 'GPUS_ALL_REGIONS' exceeded. Limit: 0.0` | Falta la cuota global de GPUs. | Pedir `GPUS-ALL-REGIONS` (sección 5). Pedir 1 pasó; pedir 2 fue negado. |
| `Contact email must be set` | Falta el correo al pedir cuota. | Agrega `--email=alex.market@kmmx.mx`. |
| `nvidia-smi: command not found` | El driver de servidor (`--gpgpu`) viene sin `nvidia-smi`. | `sudo apt-get install -y nvidia-utils-595-server`. El arranque ya lo hace. |
| `NVIDIA-SMI has failed ... couldn't communicate with the NVIDIA driver` | El driver es para un kernel nuevo; falta reiniciar. | `sudo reboot`. El arranque ya reinicia una vez. |
| `MIG mode is in pending enable state` | MIG necesita reiniciar la GPU. | En GCP `--gpu-reset` no se permite. Hay que `sudo reboot`. |
| `gcloud compute ssh` sale con código 255 | La VM sigue arrancando o reiniciando. | Espera 1 o 2 minutos y repite. Revisa que diga `RUNNING`. |
| `--tunnel-through-iap` falla | Sin regla para IAP en esa red. | La red `gpu-students` ya la trae. En la red `default` no. |
| `invalid_grant` en gcloud o Terraform | La sesión de Google venció. | Sección 3. |
| `key cannot be used for node auth` | Pegaste el token `tskey-api-` en lugar de una llave `tskey-auth-`. | Copia la llave correcta. |
| `401` o `HTTP/2 ... PROTOCOL_ERROR` en los scripts | Token mal pegado, con texto de más o revocado. | Copia solo el token `tskey-api-...`. Los scripts ya lo revisan. |
| La VM no se apaga por inactividad con MIG activo | `nvidia-smi` da `[N/A]` en uso de GPU con MIG. | Arreglado el 2026-12-26 en `startup.sh`: cuenta procesos en la GPU. Ver `journalctl -t gpu-idle`. |
| `tailscale ping` dice `direct connection not established` | Va por el relevo de Tailscale (DERP), no directo. | Normal. Si hubo líneas `pong`, funciona (18 ms en la prueba). |
| Tailscale SSH pide abrir un enlace | Modo "check" para usuarios. | Abre el enlace y aprueba. Con las reglas de alumnos (etiquetas) no se pide. |
| `new-student.sh` dice "already has a VM" | Quedó en el estado de Terraform, aunque ya se borró sola. | `./remove-student.sh NOMBRE` y luego créalo. |
| `Over the daily cap` / `Over the course cap` | El alumno ya usó sus horas. | Es lo esperado. Solo si tú decides: `--extra`. |

Lab viejo sin `gpu-join` (prueba rápida, en el lab de Iximiuz):

```
curl -fsSL https://tailscale.com/install.sh | sh
```

```
sudo systemctl start tailscaled
```

```
read -r -s -p "Llave: " KEY; echo; [ -n "$KEY" ] && sudo tailscale up --auth-key "$KEY" --hostname lab-prueba --accept-dns=false; unset KEY
```

---

## 10. Fin del curso

1. Borra a cada alumno con `remove-student.sh`.
2. Revisa que no quede ninguna VM (8.1) ni disco (8.4).
3. En [Tailscale, máquinas](https://login.tailscale.com/admin/machines), quita equipos viejos.
4. Revoca el token de API si ya no lo vas a usar.
5. Guarda `hours.log` con otro nombre (7.4).
6. Baja la cuota de GPUs si no la vas a usar (no cobra, pero evita sorpresas).
7. Revisa la factura del mes.

Para borrar **todo** el proyecto (solo si ya no habrá más cursos):

```
gcloud projects delete gpu-course-mercadoalex-26
```

**No lo corras** si vas a dar otro curso: se pierden cuotas aprobadas y configuración. Se puede recuperar hasta 30 días después con `gcloud projects undelete gpu-course-mercadoalex-26`.

---

## 11. Seguridad: qué nunca hacer

- Nunca subas a git: llaves `tskey-auth-`, el token `tskey-api-`, kubeconfigs, `terraform.tfvars`, `*.tfstate`, `students.txt`, `hours.log`. Los `.gitignore` ya los excluyen; revisa `git status` antes de cada commit.
- Nunca pegues llaves ni tokens en un chat, un correo o un documento compartido.
- Nunca metas una llave en la imagen del lab. El alumno pega la suya.
- La IP pública de una VM no se comparte. Tampoco hace falta: todo va por el túnel.
- El kubeconfig de admin de k3s da control total de la VM. Hoy se usa en el modo A. Ver pendientes (sección 13).

---

## 12. Costos de referencia (aproximados)

Revisa precios actuales en la [calculadora de GCP](https://cloud.google.com/products/calculator).

| Recurso | Por hora |
|---|---|
| A100 spot (`a2-highgpu-1g`) | 1 a 2 USD |
| A100 normal | unos 3.7 USD |
| L4 spot (`g2-standard-4`) | unos 0.25 a 0.35 USD |
| Disco 200 GB | centavos |
| Tailscale (plan gratis) | 0 |

Por alumno, curso de 1 semana con topes (8 h máximo): unos 10 USD en spot, unos 20 USD sin spot. Reserva sugerida: **20 USD por alumno**.

Google cobra por hora de VM, no por uso de GPU. Minar no sube el precio por hora, pero está prohibido por Google y por las reglas del curso, y puede suspender el proyecto.

---

## 13. Estado y pendientes

Probado el 2026-12-26:

- Red `gpu-students` creada (3 recursos).
- Lab de Iximiuz → Tailscale → VM A100 → k3s → `kubectl get nodes` desde el lab.
- MIG activo y 7 partes `1g.5gb`.
- Topes de horas (con un registro de prueba).
- Aislamiento entre alumnos con las reglas de Tailscale (2 labs, `--no-vm`): el lab de `ana` llega a su equipo y no al de `beto`.

Escrito pero **sin probar**:

- `new-student.sh` con VM real y `remove-student.sh` completos (las reglas y llaves ya se probaron).
- `gpu-join` que espera la VM y trae el kubeconfig solo.
- Imagen del lab con Tailscale (falta `make build`).

Pendiente:

2. Probar en una VM real el apagado por inactividad y que la VM no tenga cuenta de servicio (escrito el 2026-12-26).
4. Probar en una A100 la imagen pre-horneada (`gpu-course-vm-1798320592`, construida el 2026-12-26).
5. Probar en una VM real el modo restringido (sin root ni SSH; plan, sección 24). Las reglas ya pasaron 15/15 en KWOK (`terraform/gpu-student-vm/test-restricted.sh`). Se activa con `echo restricted > tailscale/mode`. Hoy está en `admin`: el alumno tiene `sudo` y usa el kubeconfig de admin.
6. Modo B (código por correo, broker) y modo C (identidad de Iximiuz), más adelante.
7. Respuesta de Ivan sobre `TAILSCALE-TUNNEL-PROPOSAL.md`.
8. Revisión del abogado de las reglas de uso y la cancelación.

---

## 14. Archivos

| Archivo | Para qué |
|---|---|
| `ADMINISTRACION-ESTUDIANTES-Y-VMS.md` | Esta guía |
| `PLAN-GPU-PARA-ALUMNOS.md` | El plan completo y las decisiones |
| `TAILSCALE-TUNNEL-PROPOSAL.md` | Documento para Ivan (inglés) |
| `course-1/index.md` | Página del curso, con las reglas de uso de GPU |
| `rootfs/Dockerfile` | Imagen del lab (incluye Tailscale) |
| `rootfs/gpu-join` | Comando del alumno para conectarse |
| `image/` | Imagen pre-horneada de la VM (Packer) |
| `terraform/gpu-network/` | Red privada de las VMs |
| `terraform/gpu-student-vm/` | VM de un alumno (`startup.sh` es el arranque) |
| `terraform/gpu-cluster/` | Clúster compartido con L4 (sin usar todavía) |
| `tailscale/new-student.sh` | Crear alumno |
| `tailscale/remove-student.sh` | Borrar alumno |
| `tailscale/build-policy.sh` | Reglas de Tailscale |
| `tailscale/README.md` | Resumen del aislamiento |
| `tailscale/students.txt` | Lista de alumnos activos (fuera de git) |
| `tailscale/hours.log` | Horas por alumno (fuera de git) |
| `tailscale/mode` | Modo del alumno: `admin` o `restricted` |
| `terraform/gpu-student-vm/restricted.yaml` | Permisos y políticas del modo restringido |
