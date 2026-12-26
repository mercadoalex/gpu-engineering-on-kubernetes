# Aislamiento de alumnos

Cada alumno solo ve su propia VM. Dos capas:

| Camino | Lo bloquea |
|---|---|
| Lab de un alumno → VM de otro | Tailscale (etiquetas y reglas) |
| VM de un alumno → VM de otro | Google Cloud (red `gpu-students` sin regla interna) |
| Internet → VM | Google Cloud (sin regla de entrada, solo IAP para el admin) |

## Etiquetas por alumno

| Etiqueta | Equipo |
|---|---|
| `tag:stu-NOMBRE-lab` | El lab de Iximiuz del alumno |
| `tag:stu-NOMBRE-gpu` | La VM con GPU del alumno |

Regla: `lab` → su `gpu`, puertos 22 y 6443. Nada más. Los admins de la red ven todo.

## Una vez por proyecto

1. Crea un token de API en Tailscale: Settings → Keys → **Generate access token**. Empieza con `tskey-api-`.
2. Crea la red de GCP:

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/terraform/gpu-network" && terraform init && terraform apply -var project_id=gpu-course-mercadoalex-26
```

## Por alumno

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale" && ./new-student.sh ana 3
```

Pide el token oculto. Crea etiquetas, reglas, 2 llaves y la VM. Al final muestra la llave del lab. Dásela al alumno en privado.

El alumno, en su lab: `gpu-join`.

Borrar al alumno:

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/tailscale" && ./remove-student.sh ana
```

## Notas

- `build-policy.sh --apply` **reemplaza** toda la política de Tailscale. La regla de fábrica (todos con todos) desaparece.
- `students.txt` no se sube a git.
- Cada alumno tiene su propio workspace de Terraform. Así una VM no borra a otra.
