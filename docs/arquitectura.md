# Análisis Arquitectónico - Alta Disponibilidad con ALB en AWS

**Asignatura:** Arquitecturas de Software  
**Plataforma:** AWS Academy Learner Lab  
**Región:** us-east-1

---

## Actividad 1 - Análisis del balanceo (Sección 17)

**¿Qué instancia respondió primero?**  
La primera en responder fue la Instancia B. No hay una razón fija para esto — el ALB elige según su algoritmo round-robin y cuál target estaba disponible en ese momento.

**¿El balanceador alternó entre ambas instancias?**  
Sí. Ejecutando `curl` varias veces seguidas se veía así:
```
Instancia B
Instancia A
Instancia B
Instancia A
Instancia A
Instancia B
Instancia A
```
No es perfecto 50/50 en cada llamada, pero a lo largo de varias peticiones distribuye entre las dos.

**¿Qué información permite confirmar que hay más de una instancia activa?**  
Las respuestas alternas entre `Instancia A` e `Instancia B` lo confirman directamente. Además, en el Target Group se veían 2 destinos en estado Healthy en zonas distintas (`us-east-1a` y `us-east-1d`).

**¿Qué papel cumple el Target Group?**  
Es el registro de a quién le puede mandar tráfico el ALB. Ahí están registradas las dos instancias, con su puerto, su zona y su estado de salud. El ALB consulta el Target Group antes de decidir a dónde enviar cada petición.

**¿Qué papel cumplen los health checks?**  
Cada 15 segundos el ALB le manda un `GET /health` a cada instancia. Si responde HTTP 200, está Healthy y recibe tráfico. Si falla 2 veces seguidas, pasa a Unhealthy y el ALB la saca de la rotación automáticamente. Es el mecanismo que hace que la falla sea transparente para el usuario.

**¿Por qué el usuario no necesita conocer las IP públicas de las instancias?**  
Porque el ALB expone un único DNS. El usuario solo ve `alb-ha-web-1818937026.us-east-1.elb.amazonaws.com` y no sabe (ni le importa) que hay dos servidores atrás. Esto también permite agregar, quitar o reemplazar instancias sin que el usuario note nada.

---

## Actividad 2 - Análisis de falla (Sección 19)

**¿Qué ocurrió cuando se detuvo el servicio en la Instancia A?**  
Maté el proceso Python con `sudo kill <PID>`. La instancia dejó de responder al health check. Después de 2 fallos consecutivos (unos 30 segundos) el ALB la marcó Unhealthy y dejó de mandarle tráfico.

**¿El sistema completo dejó de estar disponible?**  
No. Todas las peticiones siguieron llegando desde la Instancia B sin interrupciones. Para el usuario era como si nada hubiera pasado.

**¿Qué hizo el Load Balancer cuando detectó la falla?**  
Automáticamente redirigió el 100% del tráfico a `web-ha-b`. No hubo error 503, no hubo intervención manual. El health check fue el que activó todo.

**¿Qué diferencia habría si solo existiera una instancia?**  
El sistema habría devuelto un error 503 a todos los usuarios. No hay a dónde redirigir el tráfico si solo hay un destino y ese falla.

**¿Qué atributo de calidad mejora esta arquitectura?**  
Principalmente **disponibilidad** — el sistema sigue operativo aunque falle un componente. También mejora la **resiliencia** (capacidad de absorber la falla) y la **confiabilidad** (probabilidad de que el sistema esté disponible cuando se necesita).

---

## Actividad 3 - Análisis de recuperación (Sección 21)

**¿Qué ocurrió cuando la Instancia A volvió a estar disponible?**  
Al volver a iniciar el servidor Python en `web-ha-a`, empezó a responder de nuevo al health check con HTTP 200. Después de 2 respuestas exitosas el ALB la marcó Healthy y retomó el balanceo entre las dos instancias.

**¿El balanceador volvió a enviarle tráfico?**  
Sí. Volvió a alternar entre A y B exactamente igual que antes de la falla.

**¿Por qué es importante que la recuperación sea automática?**  
Porque el usuario no nota nada y no hay que hacer nada manualmente. En producción, si cada recuperación requiriera intervención humana, habría ventanas de degradación más largas y más carga operativa para el equipo.

**¿Qué limitaciones tiene esta arquitectura si la instancia no se reinicia manualmente?**  
Esta es la limitación más importante que encontré: el ALB detecta la falla y saca la instancia de la rotación, pero **no lanza una nueva instancia automáticamente**. El sistema sigue funcionando con una sola instancia, pero queda sin redundancia. Para que se reemplace sola necesitaría un Auto Scaling Group integrado con el ALB.

---

## Sección 24 - Validación arquitectónica

| Elemento | Función en la arquitectura |
|---|---|
| EC2 Instancia A (`web-ha-a`) | Servidor web en `us-east-1a`. Sirve contenido en puerto 80 y responde health checks en `/health`. Proporciona redundancia geográfica. |
| EC2 Instancia B (`web-ha-b`) | Servidor web en `us-east-1d`. Funciona como respaldo activo. Recibe tráfico en paralelo con la Instancia A. |
| Application Load Balancer | Punto de entrada único. Distribuye el tráfico, monitorea el estado de los targets y redirige automáticamente ante fallos. |
| Target Group (`tg-ha-web`) | Agrupa los destinos registrados. Mantiene el estado de salud de cada instancia y configura los parámetros de los health checks. |
| Health Check | Verifica cada 15s si una instancia puede recibir tráfico mediante `GET /health`. Determina si está Healthy o Unhealthy. |
| Security Group ALB (`alb-ha`) | Permite tráfico HTTP desde Internet (`0.0.0.0/0`) al puerto 80 del ALB. |
| Security Group EC2 (`ec2-ha`) | Permite HTTP al puerto 80 **solo desde `alb-ha`**. Bloquea el acceso directo a las instancias desde Internet. |
| Zonas de disponibilidad | `us-east-1a` y `us-east-1d`. Si una zona falla completamente, la otra sigue operativa. Elimina el punto único de falla a nivel físico. |

---

## Actividad 4 - Propuesta de mejora hacia producción (Sección 26)

**¿Cómo agregaría recuperación automática?**  
Con un **Auto Scaling Group** usando un Launch Template. Lo configuraría con `Desired: 2`, `Min: 2`, `Max: 4` e integrado con el ALB para usar sus health checks. Si una instancia falla, el ASG lanza una nueva automáticamente sin intervención manual.

**¿Cómo protegería las instancias para que no sean públicas?**  
Moviendo las EC2 a **subnets privadas**. El ALB quedaría en subnets públicas como único punto de entrada. Para que las instancias puedan acceder a internet (instalar paquetes, etc.) agregaría un **NAT Gateway** en cada AZ.

**¿Cómo agregaría HTTPS?**  
Solicitando un certificado en **AWS Certificate Manager (ACM)** y agregando un listener HTTPS en el puerto 443 del ALB con ese certificado. El listener HTTP en el 80 redirigiría automáticamente a HTTPS.

**¿Cómo registraría logs y métricas?**
- Access logs del ALB a un bucket S3
- CloudWatch Metrics para latencia, errores y healthy host count
- CloudWatch Alarms cuando el número de instancias healthy baje de 2
- CloudWatch Logs en las instancias para logs de la aplicación

**¿Cómo manejaría despliegues sin caída?**  
Con **Rolling deployment** via Auto Scaling Group: actualizando de a una instancia mientras las demás siguen en producción. O con **Blue/Green**: dos Target Groups (blue activo, green nuevo) y cambiando el peso en el ALB gradualmente de 100/0 a 0/100.

**¿Qué componentes agregaría para una base de datos altamente disponible?**
- **RDS Multi-AZ**: instancia primaria + réplica sincrónica en otra AZ con failover automático
- **RDS Read Replicas** para distribuir lecturas
- **ElastiCache** para cachear consultas frecuentes
- Todo en subnets privadas, accesible solo desde las EC2

---

## Discusión: alta disponibilidad vs recuperación automática

Lo que aprendí haciendo este lab es que alta disponibilidad y recuperación automática no son lo mismo:

- **Alta disponibilidad**: el sistema sigue respondiendo cuando algo falla (eso lo logramos con el ALB y dos instancias en distintas AZs)
- **Recuperación automática**: el sistema se repara solo sin intervención humana (eso **no** lo tenemos — necesitaríamos Auto Scaling)

En producción esa diferencia es crítica. Con lo que armé, si `web-ha-a` se cae definitivamente, el sistema sigue vivo con `web-ha-b`, pero alguien tiene que ir a levantar la instancia manualmente. Con Auto Scaling, el sistema se repara solo.