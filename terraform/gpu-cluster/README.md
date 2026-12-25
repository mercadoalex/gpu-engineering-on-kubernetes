# Clúster GPU L4 en GKE

Crea: 1 clúster zonal, 1 nodo CPU (`e2-standard-4`) y un pool GPU `g2-standard-4` (1 x L4, spot) que escala de 0 a 1.

## Costo aproximado

| Parte | Cuándo cobra |
|---|---|
| Nodo CPU | Siempre (unos 0.13 USD/h) |
| Nodo L4 spot | Solo si hay un pod pidiendo GPU |
| Nodo L4 normal (`gpu_spot=false`) | Igual, pero más caro |

Precios son estimados. Revisa la calculadora de GCP.

## Uso

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab/terraform/gpu-cluster"
cp terraform.tfvars.example terraform.tfvars   # edita project_id
terraform init
terraform plan
terraform apply
```

Conectar:

```
terraform output -raw get_credentials
```

Apagar todo al terminar el curso:

```
terraform destroy
```

## Acceso por alumno

```
./student-access.sh alice 72h
```

Crea el namespace `student-alice`, cuota de 1 GPU y `kubeconfig-alice.yaml` con token de 72 h. No lo subas a git.

## Pendiente

- Aprobar la cuota de L4 en GCP (`Compute Engine API: Preemptible/NVIDIA L4 GPUs`).
- Instalar GPU Operator y Kueue.
- Cerrar `authorized_cidrs` cuando se conozcan las IPs de Iximiuz.
