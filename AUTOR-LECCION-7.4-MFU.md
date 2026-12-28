# Notas del autor: lección 7.4 "100% Utilization Is Not Useful Work"

Para el autor (no se sube a Iximiuz). Fecha: 2026-12-28. Origen: `/Users/alexmarket/.kiro/crew/workspace/handoff/leccion-mfu-l4-vllm.md`.

Estado: **diseñada y probada con un servidor falso. No se ha corrido en una L4.**

## 1. Dónde quedó y por qué

| Decisión | Detalle |
|---|---|
| Número | **7.4**, después de 7.3 (PagedAttention y batching) |
| Motivo | La lección usa concurrencia y batching. En 7.3 ya se explicó, aquí se mide. Además 7.3 pide "correlacionar con GPU util"; esta lección explica por qué esa señal engaña |
| Efecto | La lección "vLLM vs SGLang vs NIM" pasó de 7.4 a **7.5**. Se movió la carpeta con `git mv` a `course-1/module-7/5.lesson-vllm-vs-sglang` (solo el nombre, el contenido no cambió) |
| Pendiente al publicar | En Iximiuz queda la carpeta vieja `4.lesson-vllm-vs-sglang`. `labctl content push` sin `--force` no la borra. Revisar antes |
| SYLLABUS | Módulo 7: 5 lecciones, curso 30 lecciones. Se actualizó `SYLLABUS.md` y la descripción de `course-1/module-7/0.index.md` |
| Formato | Copiado de 1.1 y 3.6 y de `.kiro/steering/iximiuz-lesson-authoring.md`: `index.md` solo con metadatos y tareas, `unit-1.md` con el contenido, `::image-box`, `::hint-box`, `::simple-task`, tabla "Key concepts reference", sección de fuentes, tarjeta de reto comentada (sin slug) |

## 2. Archivos

| Archivo | Para qué |
|---|---|
| `course-1/module-7/4.lesson-mfu-useful-work/index.md` | Metadatos y 5 tareas con su verificación |
| `course-1/module-7/4.lesson-mfu-useful-work/unit-1.md` | La lección (inglés, como el curso) |
| `course-1/module-7/4.lesson-mfu-useful-work/__static__/*.png` | 4 diagramas |
| `images-src/lesson-7.4/make_images.py` | Genera los diagramas (SVG, luego PNG) |
| `course-1/manifests/vllm-qwen2-7b.yaml` | Deployment y Service de vLLM |
| `course-1/scripts/mfu-measure.sh` | Carga, medición, MFU, CSV, scan opcional |
| Este archivo | Verificación y riesgos |

Estilo de la lección: sigla definida la primera vez, ejemplo (la cocina y la luz del horno) antes de la teoría, párrafos cortos, `amd-smi` mencionado donde aplica, enlaces a las fuentes. Los 4 diagramas están como imágenes PNG (se pueden usar en Medium).

## 3. Lo verificado (fuente y fecha de lectura: 2026-12-28)

| Dato | Valor | Fuente |
|---|---|---|
| L4, BF16 | 242 TFLOPS "con sparsity". La página dice que sin sparsity son la mitad. Denso = **121** | [Página de NVIDIA L4](https://www.nvidia.com/en-us/data-center/l4/). Coincide con la tabla de scan |
| L4, memoria | 24 GB, **300 GB/s**, TDP 72 W | Misma página |
| Qwen2-7B-Instruct | **7,615,616,512** parámetros, todos BF16, licencia Apache-2.0 | API de Hugging Face (`safetensors.total`) y ficha del modelo |
| Config del modelo | 28 capas, hidden 3584, 28 cabezas, 4 cabezas KV, vocab 152064 | `config.json` en Hugging Face |
| Contador de vLLM | `vllm:generation_tokens_total` | [Docs de métricas de vLLM](https://docs.vllm.ai/en/latest/design/metrics.html) |
| `ignore_eos` en `/v1/completions` | Existe en el código de v0.36.0 (`completion/protocol.py`) | GitHub, etiqueta v0.36.0 |
| Imagen `vllm/vllm-openai:v0.36.0` | Existe, amd64 y arm64, publicada el 2026-12-25 | Docker Hub |
| Definición de `utilization.gpu` | "Porcentaje del tiempo del último periodo de muestreo en que uno o más kernels se ejecutaban". Periodo entre 1 s y 1/6 s | [NVML](https://docs.nvidia.com/deploy/archive/R525/nvml-api/structnvmlUtilization__t.html) |
| scan v0.1.0 | Publicado el 2026-06-14, Apache-2.0, binario estático x86-64. SHA-256 de `scan_linux_amd64.tar.gz`: `47f584c2…78053d9` (la lección lo verifica) | API de GitHub, `checksums.txt`, descarga real |
| scan, tablas | `qwen2-7b` = 7e9, `l4` = 121 BF16 / 242 FP8 denso, MIG se rechaza si no se atribuye la GPU | `internal/mfu/mfu.go` |
| scan, métrica | Lee `vllm:generation_tokens_total` | `internal/scrape/parser_vllm.go` |
| scan, banda 35–50 % | El código la llama "referencia pública" sin cita concreta (lo único que leí es `mfu.go` y el README) | `mfu.go` |
| Métricas DCGM | La documentación define actividad de SM, de pipe tensor y de DRAM (nombres `DCGM_FI_PROF_*`) | [DCGM feature overview](https://docs.nvidia.com/datacenter/dcgm/latest/user-guide/feature-overview.html) |
| Enlace Kaplan et al. 2020 | El enlace abre (arXiv 2001.08361). No leí el artículo | arXiv |

## 4. Cifras calculadas aquí (aritmética, no medición)

| Cifra | Cómo |
|---|---|
| Pesos = 15,231,233,024 bytes = 15.23 GB | 7,615,616,512 × 2 |
| Parámetros que hacen cuentas = 7.07e9 | 7,615,616,512 − (152,064 × 3,584 = 544,997,376) de la tabla de embeddings |
| Paso de decode ≈ 50.8 ms (19.7 tokens/s con 1 petición) | 15.23 GB ÷ 300 GB/s |
| Techo de MFU en papel: 0.2 % (1), 1.8 % (8), 7.3 % (32), 14.6 % (64), 29.2 % (128), 58.3 % (256) | (C ÷ 0.0508) × 2 × 7e9 ÷ 121e12. Ignora lecturas de KV, prefill y sobrecarga |
| KV cache = 57,344 bytes por token (56 KiB) | 2 × 28 × 4 × 128 × 2 |
| Ejemplo 1 000 tokens/s = 14 TFLOP/s = 11.6 % | Del handoff. Está rotulado como inventado |

## 5. Lo que quedó SIN verificar

| # | Cifra o supuesto | Por qué falta | Cómo verificarlo |
|---|---|---|---|
| 1 | tokens/s, utilización y MFU reales con concurrencia 1, 8 y 32 | No hay L4 encendida | Checklist de la sección 6 |
| 2 | Que vLLM v0.36.0 (CUDA 13.2.1, según su Dockerfile) arranque Qwen2-7B en la L4 con el driver 595 | No lo corrí | Ver el log de arranque |
| 3 | Tamaño del KV cache en vLLM (mi cálculo da unos 76 000 a 94 000 tokens, con 1 a 2 GB de sobrecarga que supuse) | Es estimación. vLLM cambió cómo calcula la memoria | Leer la línea del log. La lección le pide al alumno que la anote |
| 4 | Tiempo de descarga de los 15 GB y duración total de la lección (45 a 60 min) | Estimado | Cronometrar |
| 5 | Costo por hora de la L4 y gasto de la lección | No lo consulté | Calculadora de GCP. Opción barata: grabar una corrida y mostrarla (ver sección 8) |
| 6 | Que `nvidia-smi` esté dentro del pod. En GKE suele estar en `/usr/local/nvidia/bin`. El script prueba las dos rutas y el manifiesto fija `NVIDIA_DRIVER_CAPABILITIES` | No lo corrí | `kubectl exec deploy/vllm -- nvidia-smi` |
| 7 | Que scan funcione dentro del pod (se copia con `kubectl exec -i ... cat`) y que su salida tenga la línea `MFU : x%`. El script la lee con `awk` según el ejemplo del README | Solo vi el ejemplo del README | Correrlo y mirar `~/mfu/scan-c8.txt` |
| 8 | Que `ignore_eos` haga respuestas de igual largo | Solo vi el campo en el código | Ver `vllm:request_generation_tokens` |
| 9 | Que el pico de la hoja de datos no se sostenga en la práctica. La lección lo dice, apoyada en el README de scan | No medí | Comparar con DCGM `PIPE_TENSOR_ACTIVE` |
| 10 | Que el exporter de DCGM de la L4 publique las métricas `DCGM_FI_PROF_*` por defecto | No lo revisé | Módulo 5 |
| 11 | AMD: qué mide exactamente la utilización de `amd-smi`. Pico del MI300X (1307) tomado de la tabla de scan, sin comparar con AMD | No se corrió nada en AMD | Hoja de datos de AMD |
| 12 | Que `column` y otras herramientas estén en el lab (las evité) y que `EPOCHREALTIME` exista (bash 5.2 de Ubuntu 24.04) | Lo sé de memoria | Correr el script en el lab |
| 13 | La cita de la banda "sana" de 35 a 50 % | No tiene una cita concreta | Pedirla a Ingero o dejar el texto tal cual (la lección ya dice que no hay fuente) |
| 14 | `kubectl port-forward` y `exec` en el modo restringido | Los permisos están en `restricted.yaml` (probado en KWOK, no en la VM real) | Probar en la VM |
| 15 | Modo restringido sin internet: que el PV de `hostPath` se una al PVC `models`, que Pod Security lo deje pasar, que el `initContainer` espere el `.complete` y que vLLM arranque con `/models/Qwen2-7B-Instruct` en modo sin conexión | Escrito, no corrido | Sección 10 |
| 16 | Cuánto tarda la VM en bajar los 15.24 GB desde Hugging Face, y si hay límites de descarga | No lo medí | Cronometrar `journalctl -u fetch-model` en la VM |
| 17 | Costo de hornear el modelo en la imagen (unos 15 GB más) | No consulté el precio de almacenamiento de imágenes de GCP | Calculadora de GCP. Opción barata: no hornear y bajarlo al arrancar la VM |
| 18 | Que `fetch-model.sh` funcione en Linux con Qwen2-7B | Lo probé en el Mac con un modelo diminuto (`sshleifer/tiny-gpt2`): descarga, verificación SHA-256, segunda corrida sin trabajo y reparación de un archivo dañado. No lo corrí en Linux ni con Qwen | Correrlo en la VM |
| 19 | Descarga de la imagen de vLLM (unos 11 GB) la primera vez, y límites de Docker Hub para pulls anónimos | No los medí | `with_vllm=true` en la imagen de la VM la deja lista, con la etiqueta fijada |

## 6. Checklist para correr en la L4

Dónde: el lab de Iximiuz (prompt `laborant@dev-machine`) con `gpu-join` hecho. Cada comando dice dónde corre.

1. `export KUBECONFIG=$HOME/.kube/gpu.yaml` y `kubectl get nodes`. Debe salir la L4 con `nvidia.com/gpu: 1`.
2. `kubectl apply -f` el manifiesto. Esperar a `1/1`. Anotar cuánto tardó.
3. `kubectl logs deploy/vllm`. Anotar la línea del KV cache. Debe haber sido un número de decenas de miles de tokens. Compararlo con el cálculo (punto 3 de la tabla anterior).
4. `kubectl exec deploy/vllm -- nvidia-smi`. Debe mostrar `NVIDIA L4`.
5. `bash ~/mfu-measure.sh 1 20`, `8 20`, `32 20`.

Qué debe salir (comprobaciones, no cifras prometidas):

| Revisar | Debe cumplirse | Si no |
|---|---|---|
| MFU a concurrencia 1 | Por debajo de 0.2 % (techo en papel) | Hay un dato mal: dtype, parámetros o pico |
| tokens/s a concurrencia 1 | Por debajo de unos 20 | Igual |
| tokens/s sube con la concurrencia | Normalmente sí | Mirar si hay cola o límite de `max_num_seqs` |
| Cada fila del CSV | `mfu_pct` = tokens/s × 2 × 7e9 ÷ 121e12 × 100 | Error del script |
| Utilización de `nvidia-smi` | Anotar el valor. **No se promete ninguna cifra** | |
| scan vs el cálculo propio | Mismo orden de magnitud | Revisar `--interval` y el nombre del modelo |

6. Instalar scan como dice la lección y repetir `8 20`. Anotar las dos cifras de MFU y la diferencia.
7. Con los resultados reales, escribir una tabla en la lección ("lo que obtuvimos en nuestra corrida") y rotularla como una corrida, no como una regla.
8. Borrar la VM o apagar el despliegue al terminar (`kubectl delete deploy,svc vllm`).

## 7. Riesgos de diseño

| Riesgo | Detalle | Qué hacer |
|---|---|---|
| **Modo restringido** | Resuelto en diseño el 2026-12-28 (ver sección 10). **No probado en una VM real** | Probar con la lista de la sección 10 |
| `runtimeClassName` | En la VM con k3s hace falta `runtimeClassName: nvidia`. En GKE no | La lección lo explica en una pista |
| Script desde `main` | La lección descarga `mfu-measure.sh` y el manifiesto de `main` en GitHub | Antes de publicar, fijar un commit en las dos URLs |
| scan v0.1.0 | Proyecto joven (un solo lanzamiento, 0 estrellas el día de lectura) | La lección fija v0.1.0 y verifica el checksum |
| Medio fuera de alcance | No se agregó eBPF, como pedía el handoff | |

## 8. Más barato

Una VM L4 por alumno cuesta horas de GPU contadas en su tope. Opción barata: correr esto una vez, guardar la salida (como la grabación `.cast` de scan) y que la lección enseñe el resultado grabado. Se pierde la práctica, se gana costo cero.

## 9. Publicar (cuando se pruebe)

En tu Mac:

```
cd "/Users/alexmarket/Desktop/Projects/Courses & Training/K8s_gpu_lab" && ~/.iximiuz/labctl/bin/labctl content push course gpu-engineering-on-kubernetes-7676e499 -d course-1
```

Pide confirmación para algunos archivos. Revisar que no borre nada de más (la carpeta `4.lesson-vllm-vs-sglang` vieja).

## 10. Modo restringido: cómo quedó el modelo (2026-12-28)

El problema: en modo restringido los pods del alumno no tienen internet y no pueden usar `hostPath`.

La solución:

| Pieza | Qué hace |
|---|---|
| `terraform/gpu-student-vm/fetch-model.sh` | Baja Qwen2-7B-Instruct a `/opt/models/Qwen2-7B-Instruct`, con la versión fijada (commit `f2826a00ceef68f0f2b946d945ecc0477ce4450c`) y verifica el SHA-256 de cada archivo grande. Escribe `.complete` al final. Si ya está completo, no hace nada |
| `image/` (Packer) | Con `-var with_model=true` hornea el modelo en la imagen. Sin eso, la VM lo baja al arrancar |
| `startup.sh` | En modo restringido sirve primero el kubeconfig y después lanza `fetch-model` en segundo plano (`systemd-run`). Así `gpu-join` no espera 15 GB |
| `restricted.yaml` | Un PersistentVolume de solo lectura (`course-models`, `hostPath: /opt/models`) con `claimRef` al PVC `student/models`. Nadie más lo puede unir. El alumno no puede crear PV ni usar `hostPath` en sus pods |
| `course-1/manifests/vllm-qwen2-7b-local.yaml` | Monta el PVC solo lectura, usa `HF_HUB_OFFLINE=1` y arranca con un `initContainer` que espera el `.complete` |
| `unit-1.md` | Elige el manifiesto solo: si existe el PVC `models`, usa el local |
| `mfu-measure.sh` | Ahora toma el namespace del kubeconfig (en modo restringido es `student`) |
| `test-restricted.sh` | 4 pruebas nuevas: montar el PVC pasa, `hostPath` se rechaza, crear PV se rechaza, borrar el PV se rechaza |

Verificado hoy: la lista de archivos de Qwen2-7B-Instruct en esa versión, con tamaños y SHA-256 de los 4 pedazos de pesos (suman 15,231,271,872 bytes; mis 15,231,233,024 de pesos más las cabeceras de los archivos).

Prueba en una VM real (A100 o L4, 1 hora, modo `restricted`):

1. `echo restricted > tailscale/mode` y crear al alumno con `new-student.sh`.
2. En la VM (por IAP): `journalctl -u fetch-model` y `ls -la /opt/models/Qwen2-7B-Instruct`. Debe terminar con `.complete`.
3. En el lab: `gpu-join`, luego `kubectl get pvc models` (debe decir `Bound`).
4. Seguir la lección 7.4. El pod debe pasar por `wait-for-model` y luego servir.
5. Confirmar que sin internet no pasa nada raro: `kubectl exec deploy/vllm -- curl -sS -m 5 https://huggingface.co` debe fallar. (Si no hay `curl` en el contenedor, la prueba no vale.)
6. Volver a correr `test-restricted.sh` en KWOK (hay 4 pruebas nuevas).
