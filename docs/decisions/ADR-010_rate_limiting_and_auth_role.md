# ADR-010: Autenticação de Sessão, CORS Dinâmico e Controle de Taxa (Rate Limiting)

## Status: Aceito
## Data: 2026-07-14

## Contexto
O sistema possuía dependências frágeis no painel administrativo frontend (como verificar se `customer_id === 1` para identificar o Master Admin) e um fluxo de login que repassava o token JWT no corpo da resposta HTTP (o que violava padrões de segurança e trazia riscos de vazamento do token). Além disso, não havia controle de taxa de requisições (rate limiting) para conter abusos e ataques de força bruta, e o CORS possuía domínios fixados no código.

## Decisão
Implementamos as seguintes mudanças arquiteturais:
1. **Autorização declarativa via Role (Decisão 2A):** Migramos o controle de acesso de `customer_id === 1` para um sistema de enum baseado em `role` (`regular` vs `master_admin`).
2. **Isolamento de Token JWT no Header (Decisão 1B):** O token JWT passa a trafegar exclusivamente no header `Authorization` (padrão do Devise-JWT), sendo extraído e armazenado no frontend pelo Axios via interceptor.
3. **CORS Dinâmico (Decisão 4A):** O CORS agora lê a lista de origens autorizadas da variável de ambiente `CORS_ORIGINS`, caindo para o localhost de desenvolvimento caso esteja em branco.
4. **Middleware de Controle de Taxa (Rate Limiting):** Adicionamos a gem `rack-attack` para limitar requisições (5 req/min para login, 200 req/min para ingestão de eventos, 100 req/min para API geral), com whitelist para localhost em desenvolvimento e fail-open em caso de erros no cache.

## Consequências
* ✅ **Segurança Aumentada:** O token JWT não é mais exposto no corpo de respostas e a validação de privilégios não depende mais de um ID estático.
* ✅ **Resiliência contra Abusos:** O endpoint de login e a esteira de ingestão de eventos estão protegidos contra ataques automatizados de força bruta e sobrecarga acidental.
* ✅ **Ambientes Independentes:** O mesmo código agora funciona em qualquer ambiente (dev, staging, prod) apenas alterando as variáveis de ambiente (`CORS_ORIGINS`, `VITE_API_URL`).
* ❌ **Dependência de Cache:** O `rack-attack` adiciona concorrência e dependência do `Rails.cache` (ou Redis em produção) para contar requisições, porém mitigado com a política de fail-open.
