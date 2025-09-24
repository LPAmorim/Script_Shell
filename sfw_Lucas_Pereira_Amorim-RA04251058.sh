#!/bin/bash

# Atualizando pacotes
echo "Atualizando pacotes"
sudo apt update && sudo apt upgrade -y

# Instalação das ferramentas
echo "Instalando Mysql e Node"
sudo apt install mysql-server nodejs -y

# Criando grupo para acesso a chave .pem
sudo groupadd sshusers

# Criando usuarios e adicionando aos grupos
echo "Criando Usuário sysadmin e application"
sudo useradd -m -s /bin/bash -G sshusers application
sudo useradd -m -s /bin/bash -G sudo,sshusers sysadmin
echo "sysadmin:2765" | sudo chpasswd

# Configurando grupo para acesso a chave .pem
sudo mkdir -p /etc/ssh/authorized_keys
sudo cp /home/ubuntu/.ssh/authorized_keys /etc/ssh/authorized_keys/sshusers.pub
sudo chown root:root /etc/ssh/authorized_keys/sshusers.pub
sudo chmod 644 /etc/ssh/authorized_keys/sshusers.pub

# Configurando sshd_config
echo "AuthorizedKeysFile /etc/ssh/authorized_keys/%u /etc/ssh/authorized_keys/sshusers.pub" | sudo tee -a /etc/ssh/sshd_config
echo "AllowGroups sshusers" | sudo tee -a /etc/ssh/sshd_config

# Reiniciando SSH
sudo systemctl restart ssh
