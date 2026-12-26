# Imagen pre-horneada de la VM con GPU

Una imagen de disco con todo lo lento ya instalado. La VM del alumno arranca en minutos, no en 10.

## Qué trae

| Pieza | Para qué |
|---|---|
| Driver NVIDIA 595 (server, open) + `nvidia-smi` | Usar la GPU. Ya no hace falta el reinicio del driver. |
| NVIDIA container toolkit | Que k3s pueda dar la GPU a los pods |
| Tailscale (sin llave, sin sesión) | El túnel |
| `jq`, `helm` | Scripts y lecciones |
| k3s + sus imágenes (airgap) | Kubernetes sin descargar nada |
| Chart e imágenes del GPU Operator | Instalar el operador sin bajar nada |
| `nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04` | Pod de prueba con `nvidia-smi` |
| vLLM (opcional, `with_vllm=true`) | Solo para VMs que sirven LLMs (unos 10 GB más) |

Las versiones exactas quedan en `/etc/gpu-course-image.txt` dentro de la imagen.

## Arranque: antes y después

| | Ubuntu normal | Imagen pre-horneada |
|---|---|---|
| Instalar driver | Sí, unos 5 min | No |
| Reinicio por el driver | Sí | No |
| Reinicio para MIG (A100) | Sí, a mano | Sí, automático, antes que llegue el alumno |
| Bajar Tailscale y k3s | Sí | No |
| Bajar imágenes del GPU Operator | Sí, al instalarlo | No |

## Construir la imagen

En tu **Mac**:

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/image" && packer init . && packer build .
```

Qué pasa:

1. Packer crea una VM barata sin GPU (`e2-standard-4`) en la red `gpu-students`.
2. Entra por Google IAP (no hay puertos abiertos).
3. Corre `provision.sh`: instala todo y baja las imágenes.
4. Apaga la VM, crea la imagen `gpu-course-vm-<fecha>` en la familia `gpu-course-vm` y borra la VM.

Tarda unos 10 minutos (8 min 52 s el 2026-12-26).

Con vLLM:

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/image" && packer build -var with_vllm=true .
```

Fijar la versión del GPU Operator (por defecto usa la más nueva):

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/image" && packer build -var gpu_operator_version=v25.3.0 .
```

## Cómo se usa

`tailscale/new-student.sh` busca la familia `gpu-course-vm`. Si existe, la usa. Si no, usa Ubuntu normal y el arranque lento.

Ver las imágenes:

```
gcloud compute images list --project=gpu-course-mercadoalex-26 --filter="family=gpu-course-vm"
```

Borrar una imagen vieja (con su nombre real):

```
gcloud compute images delete gpu-course-vm-1234567890 --project=gpu-course-mercadoalex-26 --quiet
```

## Costo (aproximado)

| Qué | Costo |
|---|---|
| VM constructora, unos 45 min | unos 0.10 USD |
| Guardar la imagen (unos 15 a 25 GB) | unos 1 USD al mes |
| Con vLLM (unos 10 GB más) | unos 0.50 USD más al mes |

Borra las imágenes viejas para no pagar de más.

## Si algo falla

- Packer no entra por IAP: revisa que exista la regla `gpu-students-iap-ssh` (red `gpu-students`) y que `gcloud` funcione en tu Mac.
- Un paquete del driver no existe: la rama 595 cambió de nombre. Mira `apt-cache search nvidia-headless-no-dkms` en una VM Ubuntu 22.04 y pasa otra rama con `-var driver_branch=...`.
- Alguna imagen no se bajó: `/etc/gpu-course-image.txt` dice cuántas fallaron (`images not pulled`). k3s las bajará de internet cuando se necesiten.

## Estado

Construida el 2026-12-26: `gpu-course-vm-1798320592`, en 8 min 52 s. Primer intento falló en el paso 5 (versión de k3s con HEAD, 405); arreglado. **Falta probarla en una A100.**
