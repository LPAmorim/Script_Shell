## Projeto: Automação EC2 + Docker + Node.js

Este repositório contém um script de **automação DevOps** em Bash para:

- Criar instâncias EC2 na AWS.
- Configurar grupos de usuários e permissões SSH.
- Instalar Docker, Node.js e MySQL.
- Subir container MySQL e rodar script de banco.
- Clonar aplicação Node.js e iniciar o servidor.
- Configurar Elastic IP e grupo de segurança.

---

No script, substitua:

```bash
AWS_ACCESS_KEY_ID="..."
AWS_SECRET_ACCESS_KEY="..."
AWS_SESSION_TOKEN="..."
```

Pelos dados no console da aws, após ter rodado:
```bash
cat .aws/credentials
```

## Configuração de Infraestrutura

- Preparação de variáveis de ambiente.
- Configuração AWS da instância (Tokens e Region).
- Configuração de arquitetura EC2:
  - VPC
  - Chave SSH
  - Grupo de Segurança
  - Permissões de acesso (Firewall)
  - Subnet
- Criação e associação de Elastic IP.
- Inicialização da instância.

## Configuração de Aplicação (User-data)

- Configuração de chave SSH centralizada.
- Instalação Docker, Node.js e NPM.
- Subida de container MySQL + importação do banco.
- Clonagem do repositório Node.js e start do servidor.