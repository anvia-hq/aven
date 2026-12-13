---
name: configure-providers
description: Add, change, switch or remove the person's model providers (OpenAI, Anthropic, Google Gemini, Amazon Bedrock, Google Vertex AI, Azure OpenAI, an OpenAI-compatible server) and pick models. Use when the user wants to connect a provider, change a key or a model, make one the default, or says there is no model, a model is missing, or a provider does not work.
---

# Configuring model providers

A provider is what runs the person's agents: it holds a kind, an API key and, for some kinds, an address and a default model. Providers are the person's own and follow them into every workspace. The first one added becomes the default; a thread picks provider, model and reasoning effort for each message, and each bot has its own choice in Settings > Bots (or follows the default).

## What each kind needs

| Kind                                                 | Address                                                                                                                                                                                                                                                     | Model                                                                                                  | Key                                    |
| ---------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------ | -------------------------------------- |
| OpenAI                                               | none                                                                                                                                                                                                                                                        | optional                                                                                               | required                               |
| Anthropic                                            | none                                                                                                                                                                                                                                                        | optional                                                                                               | required                               |
| Google Gemini                                        | none                                                                                                                                                                                                                                                        | optional                                                                                               | required                               |
| Amazon Bedrock                                       | the region, such as `us-east-1`: the form makes `https://bedrock-mantle.<region>.api.aws/v1`; a bot gives that address                                                                                                                                      | optional at setup (choose default in Settings > Model; lists Bedrock models once connected)            | required: a Bedrock API key            |
| Google Vertex AI                                     | the project id and location (`global`, `us-central1`, ...): the form makes `https://<location>-aiplatform.googleapis.com/v1/projects/<project>/locations/<location>/endpoints/openapi` (`aiplatform.googleapis.com` for `global`); a bot gives that address | optional at setup (add `<publisher>/<model>` under Custom models or pick in Settings > Model)          | required: a service account's JSON key |
| Azure OpenAI                                         | the resource URL, `https://<resource>.openai.azure.com` (https only, anything after the host is dropped)                                                                                                                                                    | optional at setup (lists resource deployments once connected; choose default in Settings > Model)      | required                               |
| OpenAI-compatible (Ollama, vLLM, LiteLLM, a gateway) | the server's root, such as `https://gateway.example.com/v1`                                                                                                                                                                                                 | optional at setup (lists server models or add under Custom models; choose default in Settings > Model) | optional                               |

### Presets for OpenAI-compatible services

These have no kind of their own: they are `openai-compatible` providers with a known address. Each has an inline panel of its own in Settings > Providers (**Set up**, like OpenAI), which asks only for the key (and optional custom models) and fixes the name and address; once set up, it appears as **Configured** with **Edit**. A bot gives the same address with `add_provider` (kind `openai-compatible`) and the name shown here.

| Service    | Name       | Base URL                         | Key                                                                            |
| ---------- | ---------- | -------------------------------- | ------------------------------------------------------------------------------ |
| OpenRouter | OpenRouter | `https://openrouter.ai/api/v1`   | required                                                                       |
| Groq       | Groq       | `https://api.groq.com/openai/v1` | required                                                                       |
| DeepSeek   | DeepSeek   | `https://api.deepseek.com`       | required                                                                       |
| Mistral    | Mistral    | `https://api.mistral.ai/v1`      | required                                                                       |
| xAI        | xAI        | `https://api.x.ai/v1`            | required                                                                       |
| Ollama     | Ollama     | `http://localhost:11434/v1`      | none (runs on your own machine, which the control plane must be able to reach) |

Once connected, `list_provider_models` (or **Refetch models** in Settings > Providers) lists what the service offers, and the person picks their default model and reasoning effort in **Settings > Model**.

OpenAI, Anthropic, Google Gemini, Azure and each of the services above can be added once. Amazon Bedrock can be added once for each region, and Vertex AI once for each project and location. Bedrock takes only a Bedrock API key (not AWS access keys), reaches the models AWS serves on its `bedrock-mantle` `/v1` endpoint and offers no reasoning effort. Vertex AI takes a service account key (the account needs the Vertex AI User role): Aven trades it for a one-hour access token as each run needs one, so the key is the only thing to give. A pasted access token also works but stops after an hour. Vertex has no reasoning effort and no model list, so `list_provider_models` only shows the saved model. A Gemini key comes from Google AI Studio (https://aistudio.google.com/apikey) and is not a Vertex AI credential. An OpenAI-compatible server can be added many times, one for each server.

## 1. Find out what they want

Ask in one message, with your best guess for each answer: which kind, what to call it, the address and model if the kind needs them, whether it should become the default. If the request already says it ("set up my Azure at https://acme.openai.azure.com, deployment gpt-5"), do not ask again.

## 2. If you have the provider tools (a bot)

1. `list_providers` first. If the kind is already there, change it with `update_provider` instead of adding it again.
2. `add_provider` with what you worked out. It starts with **no key**, and is not the default.
3. Right after, call `ask_provider_key`. The person types the key into a masked form in this chat; it is saved to the provider and you never see it. Your turn ends there, and they tell you when it is saved.
4. Then `list_provider_models` to prove it works. For Azure, check the deployment name is in the list; if it is not, fix `modelId` with `update_provider`. For a compatible server, check the model is there.
5. `update_provider` with `isDefault: true` only if they asked for it. A provider with no key cannot be the default.
6. Tell them what you did, and where to pick the model: the composer's model menu in a thread, Settings > Bots for a bot.

Changing a provider's address removes its key (so the key is never sent somewhere a bot chose): ask for it again with `ask_provider_key`. Removing a provider with `remove_provider` deletes its key for good: confirm first.

If the person pastes a key into the chat anyway, do not use or repeat it. Tell them to use the form, and that the key is now in the chat history, so it is worth replacing.

## 3. If you do not have them (a thread's agent, or no tool)

Send the person to Settings > Providers and give them each value:

1. Open **Settings > Providers** and press **Set up** on the kind's row (or **Add** under Amazon Bedrock, Google Vertex AI and OpenAI-compatible).
2. Fill in the connection details: name (if custom), address/region/project if applicable, and the API key (they paste it themselves), plus any custom model IDs if the server does not list models.
3. Save the provider, then open **Settings > Model** to choose the default model and reasoning effort (or pick a model per message in a thread).

## When it does not work

- **"no model" or the model menu is empty**: there is no provider yet, and the installation has no shared key. Add one.
- **"X has no API key yet"**: the provider was made without its key. Give it one: Settings > Providers > Edit, or ask a bot to show the key form.
- **"This Azure provider has no API key"**: the same, for Azure.
- **A model is missing from the list**: for Azure the list is the resource's deployments, so create the deployment in Azure first; for other kinds only models that can drive an agent are shown.
- **Bedrock says a model is not supported on this route, or it is missing from the list**: Aven reaches the `bedrock-mantle` `/v1` endpoint of the region; a model AWS serves only under another path, or in another region, is not reachable. Pick another model or add the other region. A short-term Bedrock key that expired answers 401: give a new key.
- **Vertex says the credential was refused, or 502 "Google refused the service account key"**: the key is revoked or malformed. Give a new JSON key. A 401/403 from Vertex itself means the account lacks the Vertex AI User role, or the API is not enabled in the project.
- **Azure says the deployment was not found**: pick the resource's deployment name (not the underlying model name) in **Settings > Model** or the thread model menu.
- **The context card is empty for a compatible server**: it learns the model's window from the server's `GET <address>/model/info` (LiteLLM answers it); without it no window is known and history is kept whole.
- **A reasoning effort is refused**: the model does not take that level. Pick another, or none.
