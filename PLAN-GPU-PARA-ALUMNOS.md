# Plan: GPU real para los alumnos del curso

Proyecto: `gpu-engineering-on-kubernetes`
Estado: borrador para revisar si es viable.

## 1. El problema

El curso corre en Iximiuz Labs. Esa plataforma no ofrece GPUs.
Los módulos 1 a 4 funcionan sin GPU (simulados con KWOK). Los módulos 5 a 8 necesitan una GPU real.

## 2. Idea central

Dividir el curso en dos partes.

| Parte | Módulos | Dónde corre | GPU real |
|---|---|---|---|
| Tier 1 | 1 a 4 | Iximiuz Labs (simulado) | No |
| Tier 2 | 5 a 8 | Clúster GPU externo, tuyo | Sí |

El alumno sigue en Iximiuz. Desde ahí usa `kubectl` contra el clúster externo.

## 3. Opciones comparadas

| # | Opción | Costo | Esfuerzo | Riesgo |
|---|---|---|---|---|
| 1 | Clúster GPU compartido, abierto solo en horas de clase | Bajo | Medio | Medio |
| 2 | Cada alumno crea su GPU con Terraform, se apaga sola | Medio | Medio | Costo por alumno |
| 3 | Demo en vivo y resultados pregrabados | Casi cero | Bajo | Menos práctica |
| 4 | Mover todo a otra plataforma (Brev, RunPod, Colab) | Variable | Alto | Perder Iximiuz |

## 4. Recomendación: opción 1

- Un nodo con GPU. Dos candidatos:
  - NVIDIA L4 en GCP (ya está en el diseño del curso, menos de 10 USD por sesión).
  - AMD MI300X en AMD Developer Cloud (créditos del programa AMD).
- Cada alumno recibe:
  - Un namespace propio.
  - Un archivo kubeconfig con permisos solo sobre ese namespace.
- Kueue pone cuotas de GPU por alumno.
- El nodo se prende solo en la sesión y se apaga al terminar.
- Esto es el mismo ejercicio del módulo 8 (capstone), así que enseña y resuelve a la vez.

## 5. Qué hay que revisar antes (bloqueantes)

- [ ] Los labs de Iximiuz pueden salir a internet hacia un API de Kubernetes externo.
- [ ] Los términos de AMD Developer Cloud permiten compartir la GPU con alumnos.
- [ ] El kubeconfig de alumno es de solo lectura fuera de su namespace.
- [ ] Hay un tope de gasto y un apagado automático del nodo.

## 6. Prueba de viabilidad (30 minutos)

1. Crea un lab sencillo en Iximiuz.
2. Copia ahí un kubeconfig de prueba de un clúster externo.
3. Corre este comando:

```
kubectl get nodes
```

4. Si lista los nodos, la opción 1 es viable.
5. Si falla por red, usa la opción 3 para los módulos 5 a 7 y la opción 1 solo para el capstone.

## 7. Plan de trabajo

| Paso | Qué | Estado |
|---|---|---|
| 1 | Prueba de viabilidad de red | Pendiente |
| 2 | Preguntar a Iximiuz por salida a internet | Pendiente |
| 3 | Leer términos de créditos AMD | Pendiente |
| 4 | Clúster con 1 nodo GPU con Terraform | Pendiente |
| 5 | Namespaces, kubeconfig y cuotas con Kueue | Pendiente |
| 6 | Apagado automático y tope de gasto | Pendiente |
| 7 | Probar con 1 alumno | Pendiente |

## 8. Plan B si la red falla

- Módulos 5 a 7: demo en vivo y resultados pregrabados.
- Capstone: sesión en vivo con el clúster compartido.

## 9. Comparación NVIDIA y AMD (para el programa de AMD)

Correr el módulo 7 (vLLM) en las dos GPUs y medir:

| Medida | L4 (NVIDIA) | MI300X (AMD) |
|---|---|---|
| Tokens por segundo | ? | ? |
| Costo por hora | ? | ? |
| Pasos para instalar | ? | ? |
| Problemas encontrados | ? | ? |

Ese cuadro es lo que se puede enviar como proyecto destacado al AMD AI Developer Program.
