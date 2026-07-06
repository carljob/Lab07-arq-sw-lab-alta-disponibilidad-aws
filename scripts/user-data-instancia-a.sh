#!/bin/bash
# Script de inicialización - Instancia A
# Nota: En AWS Academy los repositorios de Amazon Linux 2023
# no están disponibles, por lo que se usó Python3 como
# servidor web alternativo a Apache HTTPD.

mkdir -p /home/ec2-user/web
echo "OK" > /home/ec2-user/web/health
echo "<h1>Instancia A - Alta Disponibilidad</h1>" > /home/ec2-user/web/index.html
cd /home/ec2-user/web && sudo python3 -m http.server 80 &