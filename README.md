# 🚀TaskPilot API

[![CI](https://github.com/JTBCode86/taskpilot-api/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/JTBCode86/taskpilot-api/actions/workflows/ci.yml)

## 📑Índice

- [Descrição](#descrição)
- [Pré-requisitos](#pré-requisitos)
- [Arquitetura](#arquitetura)
  - [Fluxo de uma consulta](#fluxo-de-uma-consulta)
- [Estrutura](#estrutura)
- [Demonstração](#demonstração)
- [Como executar](#como-executar)
  - [Ambiente de desenvolvimento com Docker](#ambiente-de-desenvolvimento-com-docker)
- [Interface web](#interface-web)
- [Observabilidade local](#observabilidade-local)
- [Testes automatizados](#testes-automatizados)
  - [Testes ponta a ponta](#testes-ponta-a-ponta)
- [Autenticação](#autenticação)
- [Backup e restauração](#backup-e-restauração)
- [Migrações do banco](#migrações-do-banco)
- [Cliente Python opcional](#cliente-python-opcional)
- [Desenvolvimento e testes .NET](#desenvolvimento-e-testes-net)
- [Integração contínua](#integração-contínua)
- [Trade-offs de arquitetura](#trade-offs-de-arquitetura)
- [Próximos passos e evoluções](#próximos-passos-e-evoluções)

## 📝Descrição

O TaskPilot é um projeto didático de gerenciamento de tarefas, com API em ASP.NET Core, interface React, SQL Server e cliente de exemplo em Python. A solução permite cadastrar uma conta, confirmar o e-mail, autenticar-se e criar, consultar, editar, concluir e excluir as próprias tarefas.

Para criar uma tarefa, autentique-se e informe um título não vazio com até 256 caracteres. A tarefa pertence ao usuário do token; um título inválido retorna HTTP 400.

Tarefas próprias podem ser editadas (título, descrição, prioridade e prazo) ou excluídas permanentemente. A edição não altera o status nem a data de conclusão, inclusive em tarefas concluídas. A interface solicita confirmação antes de excluir.

O prazo é opcional e pode ser definido, alterado ou removido. Na interface, a data vale até o fim do dia no calendário local; tarefas em aberto com data anterior à data local aparecem como atrasadas. Datas passadas são permitidas e tarefas concluídas não são destacadas como atrasadas.

## 📋Pré-requisitos

Para executar a API, a interface e o banco com Docker:

- Git e Docker Engine com Compose e containers Linux.
- Arquitetura x86-64 suportada pela imagem oficial do SQL Server para Linux e pelo menos 2 GB de memória disponíveis para o banco.
- Não é necessário instalar SQL Server, Node.js ou o SDK .NET no computador para usar os containers.

Para desenvolvimento ou testes fora dos containers, instale conforme a necessidade: Node.js 22 para a interface, SDK .NET 10 para os projetos .NET e Python 3.9 ou superior para o cliente Python. Os testes ponta a ponta também precisam do Chromium instalado pelo Playwright.

## 🏗Arquitetura

O fluxo principal combina a interface React/TypeScript, a API ASP.NET Core e o SQL Server. O cliente Python é uma alternativa opcional para consumir a API.

```mermaid
flowchart LR
    Browser["Navegador"] --> Frontend["React + Vite"]
    Frontend -->|Proxy /api| API["API ASP.NET Core"]
    Python["Cliente Python opcional"] -->|HTTP + JWT| API
    API -->|SMTP| Mailpit["Mailpit local"]
    API --> Application["Aplicação"]
    Application --> Domain["Domínio"]
    API -. Configuração e dependências .-> Infrastructure["Infraestrutura"]
    Infrastructure --> Domain
    Infrastructure --> SQL["SQL Server"]
```

- **API:** expõe os endpoints HTTP, autentica com JWT e configura as dependências.
- **Aplicação:** implementa os casos de uso de tarefas e coordena as operações.
- **Domínio:** reúne entidades, regras e contratos usados pelas demais camadas.
- **Infraestrutura:** implementa acesso a dados e serviços externos; usa Entity Framework Core e procedimentos armazenados existentes.
- **Banco:** armazena os dados no SQL Server; scripts versionados inicializam e atualizam o esquema.

### 🔄Fluxo de uma consulta

![Fluxo animado de uma consulta de tarefas](docs/fluxo-dados.gif)

No exemplo simplificado, o navegador solicita as tarefas pela interface, e o proxy do Vite encaminha a requisição `/api` à API. Após a validação do JWT, a aplicação solicita os dados ao repositório na infraestrutura, que consulta o SQL Server. A resposta retorna pelo caminho inverso; a interface exibe os prazos e identifica tarefas em aberto atrasadas.

## 📁Estrutura

- `src/TaskPilot/TaskPilot.Domain`: entidades e contratos.
- `src/TaskPilot/TaskPilot.Application`: casos de uso e regras de aplicação.
- `src/TaskPilot/TaskPilot.Infrastructure`: acesso ao SQL Server e serviços externos.
- `src/TaskPilot/TaskPilot.API`: endpoints HTTP e configuração.
- `src/Banco de dados`: scripts SQL e sequência de inicialização.
- `src/taskpilot_client`: cliente Python de demonstração.
- `src/taskpilot_frontend`: interface React e TypeScript.
- `docker`: inicialização do banco e testes de migração.
- `.github/workflows`: configuração da integração contínua.
- `docs`: GIFs de demonstração e do fluxo de informações.

## 🎬Demonstração

![Demonstração do TaskPilot](docs/demo.gif)

A demonstração apresenta cadastro e confirmação de e-mail, login, gerenciamento de tarefas e prazos, filtros e ordenação, além da restauração da sessão e do logout. Os dados exibidos são fictícios.

## ▶Como executar

### 🐳Ambiente de desenvolvimento com Docker

Na raiz do repositório, copie `.env.example` para `.env` e substitua a senha de exemplo por uma senha forte, exclusiva para desenvolvimento. Para o formato da string de conexão usado aqui, não inclua ponto e vírgula, aspas ou cifrão na senha. Ela deve atender à política de complexidade do SQL Server. Defina também `TASKPILOT_JWT_KEY` como um segredo aleatório e exclusivo de pelo menos 32 bytes; a API não inicia sem ele. Nunca compartilhe ou versione `.env`.

No PowerShell, gere um segredo de 32 bytes e copie o resultado para `TASKPILOT_JWT_KEY` no `.env`:

```powershell
$bytes = New-Object byte[] 32
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
[Convert]::ToBase64String($bytes)
```

No PowerShell:

```powershell
Copy-Item .env.example .env
# Edite .env e configure MSSQL_SA_PASSWORD e TASKPILOT_JWT_KEY.
docker compose up --build -d
docker compose ps -a
docker compose logs db-init api
```

O serviço `db-init` aguarda o banco, inicializa a versão 1 em bancos vazios e aplica as migrações pendentes. Ele deve terminar com sucesso antes da API iniciar. Na primeira execução são criados os status e um usuário de demonstração de ID 1, sem senha utilizável. Se o banco já contiver objetos sem o marcador de inicialização, o processo interrompe a execução para evitar alterar dados existentes.

- Swagger: http://localhost:8080/swagger
- Caixa de entrada local do Mailpit: http://localhost:8025
- API ativa (sem dependências): http://localhost:8080/health/live
- API pronta para receber tráfego (inclui banco): http://localhost:8080/health/ready
- O endpoint legado `/health` continua equivalente à prontidão.
- A API emite logs JSON por requisição no console, com método, rota parametrizada, status, duração e `TraceId`; query string, cabeçalhos e corpo não são registrados.
- Os endpoints de tarefas exigem um token de acesso; consulte a seção Autenticação.

O Compose publica a API e a caixa de entrada do Mailpit apenas na interface local e não publica a porta do banco. O Mailpit captura as mensagens sem enviá-las à internet; abra http://localhost:8025 para consultar o link de confirmação. O volume `sql_data` mantém os dados entre reinicializações e `docker compose down`. A senha configurada na criação do volume continua sendo a senha do SQL Server; alterá-la em `.env` não muda a senha existente.
Se a porta 8080 estiver em uso, adicione `TASKPILOT_API_PORT=8081` ao `.env` e ajuste as URLs e `TASKPILOT_API_URL` do cliente.
Se o Mailpit não iniciar porque uma porta está ocupada, defina `TASKPILOT_MAILPIT_PORT` e/ou `TASKPILOT_MAILPIT_SMTP_PORT` no `.env` e ajuste a URL da caixa de entrada. O SMTP entre containers continua usando a porta interna 1025.

```powershell
docker compose down
```

**Atenção:** `docker compose down --volumes` apaga permanentemente o banco do projeto. Antes de aplicar migrações, remover volumes ou atualizar o SQL Server, faça um backup e copie-o para fora do volume. Bancos externos sem o marcador de versão não são importados automaticamente; sua adoção requer análise e migração separadas.

Este Compose é apenas para desenvolvimento: usa edição Developer, conexão interna com certificado confiado sem validação e credenciais administrativas. Apesar da autenticação, confirmação de e-mail e limitação de tentativas, ainda faltam controles operacionais e configurações adequadas para produção. Não exponha a API na internet ou em redes não confiáveis.

### VPS de staging com Caddy

O perfil de staging compila a interface React para arquivos estáticos e usa Caddy para servir a interface e encaminhar `/api` à API. Configure o domínio com DNS apontando para a VPS e permita tráfego TCP nas portas 80 e 443. O Caddy obtém e renova o certificado TLS automaticamente. Antes de iniciar, acrescente ao `.env`:

```dotenv
TASKPILOT_DOMAIN=taskpilot.seu-dominio.com
TASKPILOT_STAGING_ALLOWED_CIDR=SEU_IP_PUBLICO/32
```

Mantenha também `MSSQL_SA_PASSWORD` e `TASKPILOT_JWT_KEY` configurados. O Caddy bloqueia todas as origens fora de `TASKPILOT_STAGING_ALLOWED_CIDR`; use o IP público de quem administrará/testará o staging, não uma faixa ampla. Por padrão, o Caddy usa `172.30.0.2` na rede privada `172.30.0.0/24`, e a API confia somente nesse IP. Se essa faixa já existir na VPS, defina `TASKPILOT_CADDY_SUBNET` e `TASKPILOT_CADDY_IP` juntos, com o IP dentro da sub-rede.

Inicie o staging com:

```powershell
docker compose -f compose.yaml -f compose.staging.yaml --profile staging up --build -d
docker compose -f compose.yaml -f compose.staging.yaml --profile staging logs caddy api
```

A API roda em `Production`, o Swagger fica desabilitado, os limites de autenticação voltam a 5 logins e 3 cadastros por IP por minuto, e o acesso direto à API permanece restrito ao loopback da VPS. A interface e a API ficam disponíveis no domínio configurado, somente para o CIDR autorizado. Para encerrar sem apagar os dados:

```powershell
docker compose -f compose.yaml -f compose.staging.yaml --profile staging down
```

Este perfil ainda usa SQL Server Developer. Por padrão, as mensagens são capturadas pelo Mailpit no próprio host; para receber mensagens fora do staging, configure um relay SMTP com `TASKPILOT_SMTP_HOST`, `TASKPILOT_SMTP_PORT`, `TASKPILOT_SMTP_USERNAME`, `TASKPILOT_SMTP_PASSWORD` e `TASKPILOT_SMTP_USE_SSL`. O painel do Mailpit fica restrito ao loopback da VPS. O perfil é somente para staging protegido com dados fictícios, não para produção nem para dados pessoais/reais. Antes de liberar acesso público, ainda são necessários armazenamento/licenciamento de banco apropriado, backups testados e controles operacionais.

Para testar o staging localmente sem publicar portas, execute `.\docker\tests\Test-StagingHttps.ps1` no PowerShell com Docker disponível. O teste cria um projeto, banco, rede e certificados temporários; verifica a cadeia TLS e o hostname com uma CA local, o redirecionamento, o proxy, o bloqueio por IP e o fluxo de navegador. A CA é confiada somente no container de teste, não na máquina. O teste usa limites de autenticação elevados e não valida emissão ou renovação de certificados públicos via ACME.

As imagens do frontend e do Caddy atualizam os pacotes Alpine durante a construção e fixam o npm usado na etapa Node; essa versão do npm também precisa de atualização periódica. Para incorporar novas correções, reconstrua com imagens-base atualizadas e sem reutilizar o cache: `docker compose -f compose.yaml -f compose.staging.yaml --profile frontend --profile staging build --pull --no-cache frontend caddy`. Execute `up -d` com os mesmos arquivos e perfis para recriar os serviços. Isso não atualiza automaticamente as imagens de serviços externos, como o Mailpit, nem substitui a análise periódica de vulnerabilidades.

## 💻Interface web

Para iniciar a interface React com a API e o banco, após configurar `.env` conforme acima:

```powershell
docker compose --profile frontend up --build -d
```

Abra http://localhost:5173, crie uma conta e consulte o link enviado na caixa do Mailpit em http://localhost:8025 para confirmar o endereço antes de entrar. Contas já existentes no banco são mantidas confirmadas pela migração. A interface e a API são publicadas apenas em `127.0.0.1`; o servidor de desenvolvimento encaminha `/api` para a API pela rede interna do Compose, sem habilitar CORS indiscriminadamente. Se a porta 5173 estiver ocupada, defina `TASKPILOT_FRONTEND_PORT` no `.env` e ajuste `TASKPILOT_EMAIL_VERIFICATION_BASE_URL` para essa porta.

A lista permite filtrar tarefas por status, prioridade e prazo (incluindo as atrasadas) e ordená-las por prazo ou prioridade. Por padrão, as tarefas mais recentes aparecem primeiro.

A interface mantém o token de acesso em memória e restaura a sessão após recarregar ou reabrir o navegador. A sessão tem duração máxima absoluta de sete dias; o cookie de renovação é `HttpOnly`, `SameSite=Strict` e, em HTTPS, `Secure`. Fora de `Development`, a API exige HTTPS para esse fluxo. Ao sair, a sessão é revogada no servidor e seus tokens de acesso deixam de ser aceitos; trocar a senha também invalida a sessão. Se não for possível confirmar o logout, tente novamente. O endpoint `login` existente continua disponível para clientes externos e seus tokens não são vinculados a essa sessão. A interface de desenvolvimento utiliza um servidor próprio, não uma configuração pronta para produção. Alterações no código da interface exigem reconstruir o container com o comando acima.

Para parar os serviços sem apagar o banco:

```powershell
docker compose --profile frontend down
```

Para desenvolver a interface diretamente no computador, instale Node.js 22, inicie a API com o Compose e execute:

```powershell
cd src\taskpilot_frontend
npm ci
npm run dev
```

O proxy local usa a API em `http://127.0.0.1:8080`; se necessário, defina `TASKPILOT_PROXY_TARGET` antes de iniciar o Vite. Rode `npm run lint`, `npm test` e `npm run build` para validar a interface.

## 🔭Observabilidade local

A API pode exportar traces e métricas OpenTelemetry por OTLP para o Aspire Dashboard, executado em um container opcional. O envio fica desativado por padrão. Para habilitar, defina `TASKPILOT_OTEL_ENABLED=true` no `.env` e inicie o perfil:

```powershell
docker compose --profile observability up --build -d
```

Abra http://localhost:18888. Para iniciar também a interface web, adicione `--profile frontend`. O dashboard mostra traces de requisições ASP.NET Core, chamadas HTTP e operações SQL, além de métricas HTTP, do runtime .NET e de duração das operações SQL. Texto SQL, nomes de procedures e atributos de consultas/parâmetros são removidos dos spans; os logs continuam no console e não são exportados ao dashboard.

![Demonstração de métricas e rastreamentos OpenTelemetry](docs/observability.gif)

O dashboard é apenas para desenvolvimento e diagnóstico local: a autenticação anônima está habilitada, a interface é publicada somente em `127.0.0.1` e a porta OTLP fica restrita à rede interna do Compose. Não o exponha em redes públicas ou não confiáveis. Para parar os serviços sem apagar o banco:

```powershell
docker compose --profile observability down
```

## 🧪Testes automatizados

O projeto inclui testes unitários para .NET, Python e interface, testes de integração contra SQL Server, testes de migração, de backup e restauração e testes ponta a ponta com Playwright. As instruções de execução estão nas seções [Testes ponta a ponta](#testes-ponta-a-ponta), [Backup e restauração](#backup-e-restauração), [Migrações do banco](#migrações-do-banco) e [Desenvolvimento e testes .NET](#desenvolvimento-e-testes-net). O [CI](#integração-contínua) executa esses fluxos em ambientes isolados.

Para executar os testes unitários do cliente Python, no diretório `src\taskpilot_client`:

```powershell
python -m pip install -r requirements.txt
python -m unittest discover -s tests -v
```

Para a interface, no diretório `src\taskpilot_frontend`, execute `npm ci` e `npm test`.

### 🔍Testes ponta a ponta

Os testes Playwright usam o Chromium, criam usuários e tarefas reais e leem os e-mails no Mailpit. Execute-os somente contra uma instância de teste dedicada, nunca contra dados que queira preservar. Com API, interface e Mailpit disponíveis, no diretório `src\taskpilot_frontend`:

```powershell
npm ci
npx playwright install chromium
$env:TASKPILOT_E2E_URL = "http://127.0.0.1:5173"
$env:TASKPILOT_MAILPIT_URL = "http://127.0.0.1:8025"
npm run test:e2e
Remove-Item Env:\TASKPILOT_E2E_URL
Remove-Item Env:\TASKPILOT_MAILPIT_URL
```

Altere a URL para a porta da instância de teste. Os dados criados permanecem no banco local; no CI, o banco e o volume são isolados e removidos ao final.

## 🔐Autenticação

Os endpoints públicos de login e cadastro têm limites separados por IP: 5 tentativas de login e 3 cadastros por minuto. A confirmação permite 10 tentativas por minuto e o reenvio, 3. Ao exceder um limite, a API responde HTTP 429; as tentativas não ficam enfileiradas. O Compose de desenvolvimento, publicado apenas em `127.0.0.1`, usa limites maiores para que os testes locais compartilhem o mesmo endereço sem interferir entre si.

Atrás de um proxy reverso, a API processa `X-Forwarded-For` e `X-Forwarded-Proto` somente de proxies confiáveis. Configure `ForwardedHeaders__KnownProxies__0` com o IP privado e estático do proxy (por exemplo, o IP do serviço Caddy na rede Docker) e `AllowedHosts` com o domínio publicado. Em `Production`, a API recusa iniciar se `AllowedHosts` estiver vazio ou contiver `*`. Não confie em cabeçalhos encaminhados de qualquer origem nem em uma faixa de rede mais ampla do que a necessária. HSTS é habilitado fora do ambiente `Development`; o proxy deve encaminhar `X-Forwarded-Proto: https` para que a API reconheça as requisições HTTPS terminadas no proxy.

O cadastro (`POST /api/v1/auth/register`) retorna HTTP 202 e envia um link de confirmação. Acesse o link pelo navegador; a página exige uma ação explícita para confirmar, evitando que pré-visualizadores de e-mail consumam o token. O token aleatório tem validade de 24 horas, é armazenado somente como hash e só pode ser consumido uma vez. O login de uma conta pendente retorna HTTP 403; é possível solicitar novo link em `POST /api/v1/auth/resend-verification`, cuja resposta não revela se o endereço existe. Após confirmar, use `POST /api/v1/auth/login`; o retorno contém `accessToken`, `userId` e `expiresAt`. Envie o token como `Authorization: Bearer <token>` nos endpoints de tarefas. Há exemplos em `src/TaskPilot/TaskPilot.API/TaskPilot.http` e no Swagger.

O token expira em 30 minutos. Cada usuário só pode consultar e concluir suas próprias tarefas; o `userId` opcional na criação deve corresponder ao token. Credenciais inválidas ou token ausente retornam 401; tentativas de acesso ao resumo ou criação para outro usuário retornam 403, e a conclusão de uma tarefa de outro usuário retorna 404. Alterar a chave JWT ou a senha invalida os tokens anteriores.

O navegador usa `POST /api/v1/auth/browser-login`, `POST /api/v1/auth/refresh` e `POST /api/v1/auth/logout`, sempre na mesma origem, com o cabeçalho `X-TaskPilot-Session: 1` e `Origin` correspondente. O logout também envia o token de acesso como Bearer. O segredo do cookie é aleatório e somente seu hash é armazenado no banco; a renovação não estende o prazo de sete dias. Em HTTPS o cookie usa o prefixo `__Host-`. Os endpoints e exemplos para navegador pressupõem que o cliente mantenha o cookie entre requisições.

Sessões expiradas e revogadas permanecem no banco; antes de uso prolongado ou em produção, planeje sua remoção periódica e monitore o crescimento da tabela.

Use `PUT /api/v1/tasks/{taskId}` com `title`, `description` e `priorityLevel` (1 a 3) para editar: a resposta é HTTP 200 com o identificador atualizado. O campo opcional `dueDate` aceita uma data e hora ISO 8601; omiti-lo preserva o prazo, enquanto `null` o remove. A interface envia a data escolhida às 23:59:59.9999999 sem fuso e usa a data armazenada como data de calendário, inclusive para prazos criados por outros clientes. `DELETE /api/v1/tasks/{taskId}` exclui a tarefa e retorna HTTP 204. Tarefas inexistentes ou de outro usuário retornam 404 em ambas as operações; a exclusão também remove os vínculos de categorias da tarefa.

O usuário de demonstração existente continua sem senha utilizável e suas tarefas são preservadas. A migração marca contas preexistentes como confirmadas para não bloquear usuários que não receberam um link. Para recuperar o acesso à conta de demonstração, com os containers em execução, use o comando administrativo local abaixo e digite a nova senha duas vezes. Ele exige acesso ao banco pelo Compose e não cria uma rota pública de recuperação:

```powershell
docker compose run --rm --no-deps api reset-password 1
```

Substitua `1` pelo ID desejado. A senha não aparece na digitação; contas inativas não são alteradas. Não passe senhas como argumentos nem compartilhe tokens. A recuperação de contas reais exige um processo administrativo confiável e não deve ser exposta a clientes.

## 💾Backup e restauração

Os scripts PowerShell criam um backup completo `COPY_ONLY` do banco `TaskPilotDB` do Compose e restauram uma cópia em um projeto Docker **novo e isolado**. Não substituem um banco existente. São destinados ao SQL Server em container deste projeto; use somente backups confiáveis feitos nesse ambiente e uma versão compatível do SQL Server.

No Windows, a política de execução pode impedir os scripts `.ps1`. Consulte `Get-ExecutionPolicy -List` e, se necessário, o administrador da máquina; não é necessário alterar a política para iniciar os containers. Os testes de backup e restauração também são executados na CI em Linux.

Com o banco de origem em execução, na raiz do repositório, use um diretório existente **fora do repositório e do volume Docker**, e escolha um nome que ainda não exista:

```powershell
.\docker\Backup-Database.ps1 -Destination "C:\TaskPilotBackups\taskpilot-2026-11-30.bak"
```

O script usa o projeto Compose selecionado normalmente (incluindo `COMPOSE_PROJECT_NAME`, se definido), recusa sobrescrever o arquivo de destino e verifica o backup no SQL Server com checksum. Após a cópia, compara o SHA-256 do arquivo com o original no container. Um arquivo temporário também é criado no diretório temporário do sistema e removido ao final. Faça cópias adicionais em armazenamento separado e teste a restauração periodicamente: um volume persistente ou uma verificação de arquivo não substituem uma restauração testada.

**Proteja os backups:** eles contêm dados de usuários e hashes de senhas; não são criptografados por estes scripts. Restrinja as permissões dos diretórios de destino e temporário, use armazenamento criptografado quando necessário e nunca compartilhe ou versione os arquivos. O Git e o contexto de build Docker ignoram arquivos `.bak`, mas isso não protege outras cópias nem substitui controles de acesso.

Para testar ou recuperar o backup, defina no `.env` uma senha SQL válida para o novo container e escolha um nome de projeto ainda não usado, com o prefixo `taskpilot-restore-`:

```powershell
.\docker\Restore-Database.ps1 -BackupPath "C:\TaskPilotBackups\taskpilot-2026-11-30.bak" -ProjectName "taskpilot-restore-exemplo"
```

O script recusa projetos com recursos existentes, inicia somente um novo container de banco, verifica o arquivo e restaura `TaskPilotDB` sem usar `REPLACE`. A cópia não altera o projeto de origem. Se falhar após criar o projeto, ele é mantido para inspeção; confira `docker compose -p taskpilot-restore-exemplo logs db` e não execute novamente com o mesmo nome. Não execute restaurações concorrentes com o mesmo nome.

Para usar a cópia restaurada com API e interface, ajuste as portas caso o ambiente original esteja ativo e inicie o **mesmo projeto**. O inicializador verificará as migrações antes de iniciar a API:

```powershell
$env:TASKPILOT_API_PORT = "8081"
$env:TASKPILOT_FRONTEND_PORT = "5174"
$env:TASKPILOT_MAILPIT_PORT = "8026"
$env:TASKPILOT_MAILPIT_SMTP_PORT = "1026"
$env:TASKPILOT_EMAIL_VERIFICATION_BASE_URL = "http://localhost:5174/verify-email"
docker compose -p taskpilot-restore-exemplo --profile frontend up --build -d
```

Abra http://localhost:5174 e valide os dados esperados. As credenciais das contas são as do momento do backup. Ao terminar, `docker compose -p taskpilot-restore-exemplo --profile frontend down` para os serviços sem apagar o volume. Remova as variáveis de ambiente temporárias quando não forem mais necessárias. Não remova o volume até confirmar que os dados podem ser descartados.

O teste automatizado cria bancos e volumes temporários, valida a recuperação de dados e histórico de migrações, testa recusas de sobrescrita e backup inválido, e remove os recursos de teste:

```powershell
.\docker\tests\Test-DatabaseBackup.ps1
```

## 🗃Migrações do banco

O histórico fica em `dbo.TaskPilotSchemaVersion`. Bancos criados pela versão anterior, que já possuem a marcação de versão 1, recebem as novas migrações sem recriar tabelas ou dados. A versão 2 adiciona metadados ao histórico; seu registro de versão 1 não tem data nem checksum retroativos.
Os scripts referenciados por `init.sql` compõem a versão 1 e devem permanecer inalterados; mudanças de esquema devem ser feitas em novas migrações.

Para alterar o esquema:

1. Faça backup e adicione um arquivo em `src/Banco de dados/Migrations`, com a próxima versão sequencial de quatro dígitos, por exemplo `0003_adicionar_indice.sql`. Use somente letras minúsculas, números e sublinhados no nome e grave o arquivo em UTF-8 com finais de linha LF.
2. Escreva SQL para uma única transação, sem `GO`, comandos `:sqlcmd`, `USE` ou comandos de controle de transação. Para objetos que exigem ser o primeiro comando do lote, como procedures, use SQL dinâmico com `EXEC(N'...')`. Não inclua operações que não possam ser revertidas pela transação.
3. Pare a API com `docker compose stop api`, execute `docker compose up -d` e confira `docker compose logs db-init`. Cada migração é aplicada uma vez e registrada na mesma transação; falhas impedem a inicialização da API. Uma API que já esteja em execução não é interrompida automaticamente. Uma trava no banco serializa inicializadores concorrentes; caso dois processos tentem criar o banco vazio ao mesmo tempo, um deles pode precisar ser executado novamente.

Os arquivos aplicados são identificados pelo nome e checksum SHA-256. A migração 0003 adiciona o estado e os campos de token de verificação; contas existentes são preservadas como confirmadas. A migração 0004 cria a tabela de sessões do navegador. Não edite, renomeie ou remova uma migração aplicada: crie outra para corrigir o esquema. O inicializador também recusa lacunas ou versões desconhecidas no histórico. Após uma falha, investigue os logs e corrija a migração ainda não aplicada antes de tentar novamente. As transações não substituem backups nem testes em uma cópia dos dados.

Os testes de migração usam um banco e volume Docker temporários isolados e os removem ao terminar. No Windows, com a política local permitindo executar scripts PowerShell:

```powershell
.\docker\tests\Test-DatabaseMigrations.ps1
```

## 🐍Cliente Python opcional

O cliente usa Python 3.9+ e não é necessário para executar a API:

```powershell
cd src\taskpilot_client
python -m pip install -r requirements.txt
python main.py
```

Por padrão o cliente acessa `http://localhost:8080`. Para outra instância, defina `TASKPILOT_API_URL` antes de executá-lo. Para HTTPS, o certificado deve ser confiável pelo ambiente Python. O exemplo faz login e cria e conclui uma tarefa da conta informada. Cadastre a conta primeiro, confirme-a pelo link recebido e defina `TASKPILOT_EMAIL` e `TASKPILOT_PASSWORD` no ambiente local. Remova essas variáveis após o uso e não versione credenciais.

As dependências diretas ficam em `requirements.in`; `requirements.txt` fixa também as versões transitivas usadas pelo cliente e pela CI. Para atualizá-las, execute os comandos abaixo em ambientes virtuais separados com Python 3.9 e 3.10, no diretório do cliente:

```powershell
python -m pip install pip-tools==7.6.2
pip-compile --upgrade --no-header --strip-extras --no-emit-index-url --no-emit-trusted-host --output-file requirements-resolvido.txt requirements.in
```

Compare os dois resultados e atualize `requirements.txt`, preservando os marcadores de versão quando houver diferenças; remova os arquivos temporários, execute os testes e verifique vulnerabilidades nas duas resoluções. O arquivo fixa versões, mas não inclui hashes dos pacotes.

**Prefira Python 3.10 ou superior:** a resolução para Python 3.9 inclui versões de `requests` e `urllib3` com alertas conhecidos sem correção disponível para essa versão do Python. Use 3.9 apenas para compatibilidade em ambiente controlado e não com servidores não confiáveis.

## 🛠Desenvolvimento e testes .NET

Para compilar ou executar testes fora dos containers, instale o SDK .NET 10:

```powershell
dotnet build .\src\TaskPilot\TaskPilot.API\TaskPilot.API.csproj
dotnet test .\src\TaskPilot\TaskPilot.sln
```

Os testes de integração exigem uma instância de desenvolvimento dedicada, já inicializada pelo Compose. Eles criam tarefas permanentes no banco; não os execute em produção. Para habilitá-los:

```powershell
$env:TASKPILOT_INTEGRATION_URL = "http://localhost:8080"
dotnet test .\src\TaskPilot\TaskPilot.Integration.Tests\TaskPilot.Integration.Tests.csproj
Remove-Item Env:\TASKPILOT_INTEGRATION_URL
```

Sem essa variável, os testes de integração são marcados como inconclusivos. Para executar a API diretamente no host, configure `ConnectionStrings__TaskPilotDBConnection` com uma conexão SQL Server válida e `Jwt__SigningKey` com um segredo aleatório; o Compose não publica o banco no host por padrão.

## 🔁Integração contínua

O GitHub Actions executa o CI em cada push e pull request, ou manualmente pela aba Actions. O fluxo verifica, testa e compila a interface, compila a solução, executa os testes unitários .NET e Python, e testa a API, a recuperação local, o cliente Python, a confirmação de e-mail via Mailpit e o fluxo ponta a ponta no Chromium contra SQL Server em containers. Uma etapa separada verifica as migrações e o backup/restauração em bancos temporários. Os testes de integração precisam executar e passar, sem serem ignorados.

Os ambientes de teste usam projetos e volumes Docker isolados, removidos ao final; a senha do banco, a chave JWT e as credenciais do cliente de teste são geradas para cada execução. O teste HTTPS de staging também é executado na CI. O CI não faz deploy.

Um fluxo separado analisa as imagens da API, do frontend de desenvolvimento, do Caddy e do Mailpit em cada push e pull request, semanalmente e sob demanda. O Trivy exibe nos logs os alertas de severidade desconhecida, média, alta e crítica, sem falhar o fluxo apenas por encontrá-los; erros de construção ou análise continuam sinalizados. A base pública de vulnerabilidades é baixada antes da análise, que ocorre sem acesso à rede. Os resultados exigem avaliação de aplicabilidade e não substituem atualizações periódicas das imagens.

Outro fluxo, também executado em pushes, pull requests, semanalmente e sob demanda, audita o lock do frontend com `npm audit`, as dependências diretas e transitivas da solução com NuGet e o lock do cliente com `pip-audit` em Python 3.9 e 3.10. Os resultados são informativos: vulnerabilidades não falham o fluxo, mas falhas da auditoria ou de acesso aos dados de vulnerabilidades são sinalizadas. O relatório Python destaca separadamente os seis achados conhecidos nas versões de `requests` e `urllib3` do Python 3.9 e quaisquer outros; eles não são ignorados. Revise essa referência quando os pacotes ou advisories mudarem. As ferramentas consultam serviços externos sobre nomes e versões dos pacotes.

Na análise de 30/11/2026, restaram 15 alertas altos no compilador TypeScript 7.0.2, ferramenta de desenvolvimento, e dois em bibliotecas Go do Caddy 2.11.9: [CVE-2026-116587](https://github.com/advisories/GHSA-mgcc-cww5-fp2q) e [CVE-2026-78661](https://pkg.go.dev/vuln/GO-2026-6860). A exploração nesta configuração não foi comprovada. Acompanhe atualizações estáveis dos fornecedores, reconstrua as imagens e reavalie os relatórios; não suprima os alertas apenas pela presença nesta lista.

## ⚖Trade-offs de arquitetura

| Decisão | Benefícios | Limitações |
| --- | --- | --- |
| SQL Server em container | Dispensa a instalação local do banco e aproxima os ambientes de desenvolvimento. | Exige Docker, memória e arquitetura compatível. O volume mantém os dados e precisa de backup. |
| Interface via servidor de desenvolvimento e proxy | Mantém a API na mesma origem do navegador sem liberar CORS globalmente; é prático localmente. | Não é uma configuração de hospedagem de produção. |
| Sessão do navegador | Restaura o acesso por até sete dias e permite revogação no logout. | O cookie de sessão exige proteção do navegador e HTTPS fora de desenvolvimento; clientes legados usam o login independente. |
| Entity Framework Core e procedimentos armazenados | Permitem estudar as duas abordagens de acesso a dados. | Exigem manter lógica de acesso a dados em mais de um lugar e cuidar da compatibilidade das migrações. |

## 🧭Próximos passos e evoluções

Ideias para evolução do projeto:

1. **Segurança e produção:** o perfil de staging fornece HTTPS com Caddy e restrição por CIDR; a API confia somente no IP configurado do proxy e exige confirmação de e-mail. Antes de produção, ainda são necessários banco com licença/configuração adequada, política de backups externos e restaurações periódicas, configuração SMTP real e controles operacionais.
2. **Observabilidade em produção:** escolher um destino OTLP com retenção, alertas e controles de acesso adequados; o dashboard local desta etapa não é uma solução de monitoramento de produção.
