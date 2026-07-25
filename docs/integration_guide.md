# Guia de Integração — Backend & Frontend

Este documento descreve detalhadamente o fluxo interno de processamento do backend (Platform Integration) e oferece diretrizes práticas para o frontend se conectar e interagir de forma otimizada com a API.

---

## 1. Funcionamento Detalhado do Backend

O backend opera como um pipeline assíncrono robusto e distribuído, projetado para suportar alta concorrência e garantir a entrega única de eventos para sistemas externos (Salesforce, SAP, Webhooks).

```mermaid
sequenceDiagram
    participant FE as Frontend / Origem
    participant API as Rails API (Puma)
    participant DB as PostgreSQL
    participant Worker as Solid Queue Worker
    participant Ext as Destinos (Salesforce/SAP/WH)

    FE->>API: POST /api/v1/events (com X-API-KEY)
    alt Chave Inválida
        API-->>FE: 401 Unauthorized
    else Validação e Idempotência
        API->>DB: Checa unicidade de external_id + project_id
        alt Duplicado
            API-->>FE: 409 Conflict
        else Novo Evento
            API->>DB: Insere Evento (status: PENDING)
            API->>DB: Enfileira ProcessEventJob (Solid Queue)
            API-->>FE: 202 Accepted
        end
    end

    Note over Worker,DB: Processamento Assíncrono
    Worker->>DB: Adquire Lock Atômico (PENDING -> PROCESSING)
    alt Lock Não Adquirido (Outro Worker Processando)
        Worker-->>Worker: Aborta execução silenciosamente
    else Lock Adquirido
        Worker->>DB: Busca Mappings do Projeto para o event_type
        loop Para cada Mapping
            Worker->>Worker: Extrai e transforma campos (MappingEngine)
            Worker->>Worker: Valida campos requeridos e tipos
            Worker->>DB: Registra Job de Envio
            Worker->>Ext: Despacha payload para destino
            Ext-->>Worker: Resposta 2xx (Sucesso) ou Erro
            Worker->>DB: Atualiza status do Job (success / failed)
        end
        Worker->>DB: EventLifecycleManager finaliza Evento (SUCCESS / FAILED)
        Worker->>DB: Registra AuditLog da execução
    end
```

### Garantia de Idempotência e Concorrência
1. **Idempotência (Ingestão):** O banco de dados possui um índice único composto por `(project_id, external_id)`. Se a mesma chave externa for enviada duas vezes para o mesmo projeto, a API retorna `409 Conflict` imediatamente no Puma.
2. **Lock Atômico (Processamento):** Antes de iniciar as conexões externas, o `ProcessEventJob` executa um comando SQL `UPDATE` direto no PostgreSQL:
   ```sql
   UPDATE events SET status = 'PROCESSING' WHERE id = 'uuid' AND status = 'PENDING'
   ```
   Se o retorno de linhas afetadas for `1`, o worker atual prossegue. Se for `0`, outro worker já iniciou o processamento, e a execução atual é abortada imediatamente para evitar chamadas duplicadas às APIs externas.

---

## 2. Instruções de Integração para o Frontend

Para conectar o Painel Administrativo React/Vue com o backend de forma limpa, segura e resiliente, siga as práticas detalhadas abaixo.

### 2.1 Autenticação e Gestão de Sessão (JWT)
O painel administrativo usa autenticação stateless via JSON Web Tokens (JWT) com denylist no banco de dados.

*   **Endpoint de Login:** `POST /api/v1/auth/login`
    - **Payload:** `{ "user": { "email": "usuario@exemplo.com", "password": "senhaprotegida" } }`
    - **Retorno:** O token JWT é retornado no header `Authorization` da resposta HTTP no formato `Bearer <token>`.
*   **Armazenamento do Token:** Salve o token em `sessionStorage` (mais seguro contra XSS) ou `localStorage`.
*   **Uso nas Requisições:** Em toda chamada subsequente às rotas `/api/v1/customers`, `/api/v1/users`, etc., anexe o header de autorização:
    ```http
    Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...
    ```
*   **Logout:** Para invalidar o token no servidor, faça uma chamada `DELETE /api/v1/auth/logout` incluindo o header `Authorization`.

### 2.2 Tratamento de Erros e Limitação de Taxa (Rate Limit)
O backend utiliza a gem `Rack::Attack` para proteger contra abuso e ataques de força bruta, retornando `HTTP 429 Too Many Requests` quando o limite é ultrapassado.

1. **Captura do HTTP 429:**
   Caso a requisição falhe com status `429`, o frontend deve ler o header `Retry-After` para saber quantos segundos esperar antes de reenviar a chamada.
2. **Implementação de Exponential Backoff:**
   Para operações em lote executadas pelo frontend (ex: reprocessamento manual de múltiplos eventos), implemente uma fila com atraso exponencial (ex: esperar 1s, depois 2s, depois 4s...) ao encontrar falhas de rede ou limites de taxa.
3. **Erros de Validação (HTTP 422):**
   Erros de validação retornam um JSON padronizado com os detalhes dos campos incorretos:
   ```json
   { "errors": { "email": ["não é válido", "já está em uso"] } }
   ```
   Trate esses retornos para exibir alertas amigáveis diretamente nos inputs do formulário.

### 2.3 Exemplo Prático de Cliente HTTP (Axios)

Abaixo está um exemplo de configuração de um cliente HTTP em Javascript com tratamento de interceptores para gerenciar tokens expirados e erros comuns:

```javascript
import axios from 'axios';

const api = axios.create({
  baseURL: 'http://localhost:3000/api/v1',
  timeout: 10000,
});

// Interceptor de Requisição: Injeta o JWT salvo
api.interceptors.request.use((config) => {
  const token = localStorage.getItem('admin_jwt_token');
  if (token) {
    config.headers.Authorization = `Bearer ${token}`;
  }
  return config;
}, (error) => {
  return Promise.reject(error);
});

// Interceptor de Resposta: Trata autenticação expirada e Rate Limits
api.interceptors.response.use(
  (response) => {
    // Se for login, extrai o token do header e armazena
    if (response.config.url.endsWith('/auth/login') && response.headers.authorization) {
      const token = response.headers.authorization.split(' ')[1];
      localStorage.setItem('admin_jwt_token', token);
    }
    return response;
  },
  async (error) => {
    const originalRequest = error.config;

    // 1. Trata Token Expirado / Não Autorizado (401)
    if (error.response?.status === 401 && !originalRequest._retry) {
      originalRequest._retry = true;
      localStorage.removeItem('admin_jwt_token');
      window.location.href = '/login'; // Redireciona para login
    }

    // 2. Trata Limite de Taxa (429)
    if (error.response?.status === 429) {
      const retryAfter = parseInt(error.response.headers['retry-after'] || '5', 10);
      console.warn(`Rate limit atingido. Tentando novamente em ${retryAfter} segundos.`);
      await new Promise(resolve => setTimeout(resolve, retryAfter * 1000));
      return api(originalRequest);
    }

    return Promise.reject(error);
  }
);

export default api;
```
