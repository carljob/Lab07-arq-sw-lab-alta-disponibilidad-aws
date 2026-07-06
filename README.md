# Lab 07 - Alta Disponibilidad con Application Load Balancer en AWS

**Asignatura:** Arquitecturas de Software  
**Plataforma:** AWS Academy Learner Lab  
**Región:** `us-east-1`

---

## ¿De qué trata este laboratorio?

En este lab implementé una arquitectura de alta disponibilidad en AWS. La idea es simple pero poderosa: en vez de tener un solo servidor que si se cae deja todo abajo, se usan dos servidores en zonas diferentes con un balanceador de carga al frente. Si uno falla, el otro sigue respondiendo sin que el usuario note nada.

Lo que armé fue esto:

```
Usuario / curl
      ↓
Application Load Balancer (alb-ha-web)
DNS: alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
      ↓                         ↓
EC2 web-ha-a               EC2 web-ha-b
AZ: us-east-1a             AZ: us-east-1d
Python HTTP:80             Python HTTP:80
subnet-09fa58e74f          subnet-04e3c0e821
```

---

## Recursos creados

| Recurso | Nombre | Detalle |
|---|---|---|
| EC2 Instancia A | `web-ha-a` | `t3.micro`, `us-east-1a`, `subnet-09fa58e74fd349441` |
| EC2 Instancia B | `web-ha-b` | `t3.micro`, `us-east-1d`, `subnet-04e3c0e8218cb6d0c` |
| Load Balancer | `alb-ha-web` | Internet-facing, HTTP:80 |
| Target Group | `tg-ha-web` | HTTP:80, health check en `/health` |
| Security Group ALB | `alb-ha` | HTTP 80 desde `0.0.0.0/0` |
| Security Group EC2 | `ec2-ha` | HTTP 80 solo desde `alb-ha` |

---

## Instancias EC2 creadas

![Instancias EC2](capturas/01-instancias-ec2.png)

---

## El problema con Apache (httpd) en AWS Academy

El lab pide instalar Apache con `dnf install -y httpd`, pero en AWS Academy esto no funciona. Los repositorios de Amazon Linux 2023 no son accesibles desde las instancias, y el comando falla así:

```
Curl error (28): Timeout was reached for
https://al2023-repos-us-east-1-de612dc2.s3.dualstack.us-east-1.amazonaws.com/...
Connection timed out after 30000 milliseconds
Error: Unable to find a match: httpd
```

Lo interesante es que sí hay internet — `curl google.com` responde sin problema. El bloqueo es específico al endpoint de S3 de los repositorios de Amazon Linux, algo propio del entorno restringido de AWS Academy.

La solución fue usar **Python3 HTTP Server**, que ya viene instalado en Amazon Linux 2023:

```bash
cd /home/ec2-user/web && sudo python3 -m http.server 80 &
```

Funciona igual que Apache para este lab: sirve archivos en el puerto 80 y responde al health check con HTTP 200. El ALB no distingue si es Apache o Python — solo le importa que `/health` responda 200.

---

## Estructura del repositorio

```
Lab07-arq-sw-lab-alta-disponibilidad-aws/
├── README.md
├── docs/
│   └── arquitectura.md
├── scripts/
│   ├── user-data-instancia-a.sh
│   └── user-data-instancia-b.sh
└── capturas/
    ├── 01-instancias-ec2.png
    ├── 02-target-group-healthy.png
    ├── 03-alb-creado.png
    ├── 04-respuesta-instancia-a.png
    ├── 05-respuesta-instancia.png
    ├── 06-falla-simulada-unhealthy.png
    ├── 06-falla-simulada-unhealthy.1.png
    └── 07-recuperacion-instancia-a.png
```

---

## Scripts usados

### Instancia A
```bash
#!/bin/bash
mkdir -p /home/ec2-user/web
echo "OK" > /home/ec2-user/web/health
echo "<h1>Instancia A - Alta Disponibilidad</h1>" > /home/ec2-user/web/index.html
cd /home/ec2-user/web && sudo python3 -m http.server 80 &
```

### Instancia B
```bash
#!/bin/bash
mkdir -p /home/ec2-user/web
echo "OK" > /home/ec2-user/web/health
echo "<h1>Instancia B - Alta Disponibilidad</h1>" > /home/ec2-user/web/index.html
cd /home/ec2-user/web && sudo python3 -m http.server 80 &
```

---

## Configuración del Health Check

| Parámetro | Valor |
|---|---|
| Protocolo | HTTP |
| Ruta | `/health` |
| Puerto | Puerto de tráfico (80) |
| Umbral healthy | 2 comprobaciones exitosas |
| Umbral unhealthy | 2 comprobaciones fallidas |
| Timeout | 5 segundos |
| Intervalo | 15 segundos |
| Códigos de éxito | 200 |

---

## Target Group con instancias Healthy

![Target Group Healthy](capturas/02-target-group-healthy.png)

---

## Application Load Balancer activo

![ALB Creado](capturas/03-alb-creado.png)

---

## Evidencia del balanceo

```
C:\> curl http://alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
<h1>Instancia B</h1>

C:\> curl http://alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
<h1>Instancia A</h1>

C:\> curl http://alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
<h1>Instancia B</h1>

C:\> curl http://alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
<h1>Instancia A</h1>
```

![Respuesta Instancia A](capturas/04-respuesta-instancia-a.png)

![Respuesta Instancia B](capturas/05-respuesta-instancia.png)

---

## Evidencia de simulación de falla

Maté el proceso Python en `web-ha-a` con `sudo kill <PID>`. Después de ~30 segundos el ALB la marcó Unhealthy y todo el tráfico fue a `web-ha-b`:

```
C:\> curl http://alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
<h1>Instancia B</h1>

C:\> curl http://alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
<h1>Instancia B</h1>

C:\> curl http://alb-ha-web-1818937026.us-east-1.elb.amazonaws.com
<h1>Instancia B</h1>
```

El sistema nunca dejó de responder.

![Falla simulada - Target Unhealthy](capturas/06-falla-simulada-unhealthy.png)

![Falla simulada - detalle](capturas/06-falla-simulada-unhealthy.1.png)

---

## Evidencia de recuperación

Al reiniciar el servidor Python en `web-ha-a`, el ALB la detectó Healthy y retomó el balanceo entre ambas instancias.

![Recuperación Instancia A](capturas/07-recuperacion-instancia-a.png)

---

## Limitaciones de lo que hice

- El servidor Python no arranca solo si la instancia se reinicia
- No hay Auto Scaling — si una instancia muere, no se reemplaza sola
- Las instancias tienen IP pública (en producción deberían estar en subnets privadas)
- No hay HTTPS
- No hay logs centralizados ni alertas

Ver propuesta de mejora en `docs/arquitectura.md`.