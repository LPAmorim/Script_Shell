#!/bin/bash

# Preparando variaveis
AWS_ACCESS_KEY_ID="..."
AWS_SECRET_ACCESS_KEY="..."
AWS_SESSION_TOKEN="..."

AWS_REGION="us-east-1"
DEFAULT_OUTPUT_FORMAT="json"

# Infra: read -r -d '' data <<'EOF' ou cat > user-data.sh <<'EOF
read -r -d '' SET_CONFIG_APLICACAO <<'EOF'
#!/bin/bash

# Criar grupo SSH compartilhado (.pem)
groupadd sshusers

# Criando usuários (sysadmin & application)
useradd -m -s /bin/bash -G sudo,sshusers sysadmin
useradd -m -s /bin/bash -G sudo,sshusers application 
echo "application:1234" | chpasswd 
chage -d 0 application 

# Ajustar grupos extras
usermod -aG sshusers ubuntu

# Criar diretório de chaves centralizado
mkdir -p /etc/ssh/authorized_keys
cp /home/ubuntu/.ssh/authorized_keys /etc/ssh/authorized_keys/sshusers.pub
chown root:root /etc/ssh/authorized_keys/sshusers.pub
chmod 644 /etc/ssh/authorized_keys/sshusers.pub

# Configurar sshd para usar chave centralizada e restringir ao grupo sshusers
SSHD_CONFIG="/etc/ssh/sshd_config"

echo "" >> $SSHD_CONFIG
echo "AuthorizedKeysFile /etc/ssh/authorized_keys/%u /etc/ssh/authorized_keys/sshusers.pub" >> $SSHD_CONFIG
echo "AllowGroups sshusers" >> $SSHD_CONFIG

# Atualizar pacotes e instalar docker(mysql), nodejs e npm
apt-get update -y
apt-get install -y ca-certificates curl nodejs npm

install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
  $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" | \
  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Adicionar usuários ao grupo Docker
usermod -aG docker ubuntu
usermod -aG docker sysadmin
usermod -aG docker application

# Subir container MySQL
sudo docker pull mysql:latest
sudo docker run -d -p 3306:3306 --name mysql-bd -e MYSQL_ROOT_PASSWORD=bitware100 mysql:latest

# Baixando o script SQL do projeto
cd /
curl -O https://raw.githubusercontent.com/BitWarePI/WebSite/main/src/database/bitware_db.sql

# Clonar aplicação do projeto
git clone -b main --single-branch https://github.com/BitWarePI/WebSite

echo "Aguardando MySQL iniciar..."
until docker exec mysql-bd mysqladmin ping -h "localhost" --silent; do
    sleep 3
done

# Executando script SQL dentro do container
sudo docker exec -i mysql-bd mysql -u root -pbitware100 < /bitware_db.sql

# Criando usuário da aplicação
sudo docker exec -i mysql-bd mysql -u root -pbitware100 -e "
CREATE USER 'bitware'@'%' IDENTIFIED BY 'sptech';
GRANT ALL PRIVILEGES ON bitware_db.* TO 'bitware'@'%';
FLUSH PRIVILEGES;"

cd /WebSite
npm install
nohup npm start &

# Reiniciar SSH
systemctl reload  ssh || systemctl reload  sshd
EOF

# Nome dos recursos
KEY_NAME="key_standard"
SECURITY_GROUP_NAME="lpa-077"
SECURITY_GROUP_DESC="Grupo de seguranca amorim 077"
INSTANCE_NAME="bit-coin-pi"
VOLUME_SIZE=10

# Configurando AWS da instancia
aws configure set aws_access_key_id $AWS_ACCESS_KEY_ID
aws configure set aws_secret_access_key $AWS_SECRET_ACCESS_KEY
aws configure set aws_session_token $AWS_SESSION_TOKEN
aws configure set region $AWS_REGION
aws configure set output $DEFAULT_OUTPUT_FORMAT
echo "=== Credenciais configuradas ==="

# Checar VPC
echo "Buscando VPC padrão..."
VPC_ID=$(aws ec2 describe-vpcs \
  --query "Vpcs[?IsDefault==\`true\`].VpcId" \
  --output text)
echo "VPC padrão encontrada: $VPC_ID"

# Validado VPC
if [ -z "$VPC_ID" ] || [ "$VPC_ID" == "None" ]; then 
    VPC_ID="..."
fi

# Criar par de chaves
# Verifica se a chave já existe na AWS
if aws ec2 describe-key-pairs --key-names "$KEY_NAME" >/dev/null 2>&1; then
  echo "A key pair '$KEY_NAME' já existe na AWS. Usando ela..."
else
  aws ec2 create-key-pair \
    --key-name "$KEY_NAME" \
    --query 'KeyMaterial' \
    --output text > "./${KEY_NAME}.pem"

  chmod 400 "${KEY_NAME}.pem"
  echo "Par de chaves criado e salvo em ${KEY_NAME}.pem"
fi

# Verificando Grupo de Segurança 
SECURITY_GROUP_ID=$(aws ec2 describe-security-groups \
  --filters Name=group-name,Values=$SECURITY_GROUP_NAME Name=vpc-id,Values=$VPC_ID \
  --query "SecurityGroups[0].GroupId" \
  --output text)

if [ "$SECURITY_GROUP_ID" = "None" ] || [ -z "$SECURITY_GROUP_ID" ]; then
  SECURITY_GROUP_ID=$(aws ec2 create-security-group \
    --group-name "$SECURITY_GROUP_NAME" \
    --description "$SECURITY_GROUP_DESC" \
    --vpc-id "$VPC_ID" \
    --query 'GroupId' \
    --output text)
  echo ">>> Grupo de segurança criado: $SECURITY_GROUP_ID"
  echo "Liberando acesso HTTP (porta 3333), SSH (porta 22), MySQL (porta 3306)"
else
  echo ">>> Grupo de segurança já existe: $SECURITY_GROUP_ID"
fi

# Adicionando Regras de Firewal
aws ec2 authorize-security-group-ingress \
  --group-id $SECURITY_GROUP_ID \
  --protocol tcp \
  --port 3333 \
  --cidr 0.0.0.0/0 2>/dev/null || true

aws ec2 authorize-security-group-ingress \
  --group-id $SECURITY_GROUP_ID \
  --protocol tcp \
  --port 22 \
  --cidr 0.0.0.0/0 2>/dev/null || true

aws ec2 authorize-security-group-ingress \
  --group-id $SECURITY_GROUP_ID \
  --protocol tcp \
  --port 3306 \
  --cidr 0.0.0.0/0 2>/dev/null || true
echo "Regras de firewall aplicadas"

# Subnet Padrão ou disponivel
echo "Buscando primeira subnet disponível..."
SUBNET_ID=$(aws ec2 describe-subnets \
  --query "Subnets[0].SubnetId" \
  --output text)
echo "Subnet selecionada: $SUBNET_ID"

# ====== CRIANDO INSTÂNCIA ======
echo "Criando instância EC2..."
INSTANCE_ID=$(aws ec2 run-instances \
  --image-id ami-053b0d53c279acc90 \
  --count 1 \
  --instance-type t3.small \
  --key-name $KEY_NAME \
  --security-group-ids $SECURITY_GROUP_ID \
  --subnet-id $SUBNET_ID \
  --block-device-mappings \
  "[{\"DeviceName\":\"/dev/sda1\",\"Ebs\":{\"VolumeSize\":$VOLUME_SIZE,\"VolumeType\":\"gp3\",\"DeleteOnTermination\":true}}]" \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$INSTANCE_NAME}]" \
  --user-data "$SET_CONFIG_APLICACAO" \
  --query "Instances[0].InstanceId" --output text \
)
echo "Instância criada: $INSTANCE_ID"

# Esperar instância ficar ativa
echo "Aguardando instância ficar ativa..."
aws ec2 wait instance-status-ok --instance-ids $INSTANCE_ID
echo "Instância em execução."

# VINCULAR ELASTIC IP
echo "Associando Elastic IP..."
aws ec2 associate-address \
  --instance-id $INSTANCE_ID \
  --public-ip "..."
echo "Elastic IP associado à instância"

echo "======= Fim do Processo de Automação ======="
