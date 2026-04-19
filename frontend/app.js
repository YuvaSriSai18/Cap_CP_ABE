const storageKeys = {
  apiUrl: "cpabe.apiUrl",
  bearerToken: "cpabe.bearerToken",
  activeUserId: "cpabe.activeUserId",
  secretKey: "cpabe.secretKey",
  partialCiphertext: "cpabe.partialCiphertext",
  finalPlaintext: "cpabe.finalPlaintext",
};

function $(id) { return document.getElementById(id); }
function pretty(value) { return typeof value === "string" ? value : JSON.stringify(value, null, 2); }
function setOutput(id, value) { $(id).textContent = pretty(value); }

function loadConfig() {
  $("api-url").value = localStorage.getItem(storageKeys.apiUrl) || "http://localhost:8000";
  $("bearer-token").value = localStorage.getItem(storageKeys.bearerToken) || "";
  $("secret-key-input").value = localStorage.getItem(storageKeys.secretKey) || "";
  $("partial-ciphertext-input").value = localStorage.getItem(storageKeys.partialCiphertext) || "";
  updateSubjectIndicator();
}

function saveConfig() {
  localStorage.setItem(storageKeys.apiUrl, $("api-url").value.trim());
  localStorage.setItem(storageKeys.bearerToken, $("bearer-token").value.trim());
  updateSubjectIndicator();
  setOutput("connection-output", { saved: true, api_url: $("api-url").value.trim() });
}

function getApiUrl() { return ($("api-url").value || "").trim().replace(/\/+$/, ""); }
function getToken() { return ($("bearer-token").value || "").trim(); }

function updateSubjectIndicator() {
  const token = getToken();
  if (!token) {
    $("subject-indicator").textContent = "No token";
    return;
  }
  try {
    const payload = JSON.parse(atob(token.split(".")[1]));
    $("subject-indicator").textContent = payload.sub || "Token loaded";
  } catch {
    $("subject-indicator").textContent = "Token loaded";
  }
}

async function apiRequest(path, options = {}) {
  const apiUrl = getApiUrl();
  const token = getToken();
  if (!apiUrl) throw new Error("Backend URL is required");
  if (!token && path !== "/health" && path !== "/setup/status" && path !== "/") {
    throw new Error("Bearer token is required for this request");
  }

  const headers = new Headers(options.headers || {});
  if (!(options.body instanceof FormData) && !headers.has("Content-Type")) {
    headers.set("Content-Type", "application/json");
  }
  if (token) headers.set("Authorization", `Bearer ${token}`);
  const activeUserId = localStorage.getItem(storageKeys.activeUserId) || "";
  if (activeUserId.trim()) headers.set("X-User-Id", activeUserId.trim());

  const response = await fetch(`${apiUrl}${path}`, { ...options, headers });
  const text = await response.text();
  let body = text;
  try { body = text ? JSON.parse(text) : {}; } catch {}
  if (!response.ok) {
    const detail = typeof body === "object" && body !== null ? body.detail || body.error || body : body;
    throw new Error(typeof detail === "string" ? detail : JSON.stringify(detail, null, 2));
  }
  return body;
}

function parseCsv(value) {
  return value.split(",").map((item) => item.trim()).filter(Boolean);
}

function parseJsonInput(value, label) {
  try { return JSON.parse(value); }
  catch { throw new Error(`${label} must be valid JSON`); }
}

async function checkHealth() {
  const result = await apiRequest("/health");
  $("health-indicator").textContent = result.status || "ok";
  setOutput("connection-output", result);
}

async function checkSetup() {
  const result = await apiRequest("/setup/status");
  $("setup-indicator").textContent = result.status || "unknown";
  setOutput("connection-output", result);
}

async function registerUser(event) {
  event.preventDefault();
  const form = new FormData(event.currentTarget);
  const payload = {
    email: String(form.get("email") || "").trim(),
    organization: String(form.get("organization") || "").trim(),
    attributes: parseCsv(String(form.get("attributes") || "")),
    certificate: String(form.get("certificate") || "").trim(),
    private_key_pem: String(form.get("private_key_pem") || "").trim() || null,
    msp_id: String(form.get("msp_id") || "").trim() || null,
  };

  const result = await apiRequest("/users/register", {
    method: "POST",
    body: JSON.stringify(payload),
  });

  if (result.secret_key) {
    const serialized = JSON.stringify(result.secret_key, null, 2);
    localStorage.setItem(storageKeys.secretKey, serialized);
    $("secret-key-input").value = serialized;
  }
  if (result.user_id) {
    localStorage.setItem(storageKeys.activeUserId, String(result.user_id).trim().toLowerCase());
  }
  // Registration can change active identity; clear stale decrypt artifacts.
  $("partial-ciphertext-input").value = "";
  localStorage.removeItem(storageKeys.partialCiphertext);
  localStorage.removeItem(storageKeys.finalPlaintext);
  setOutput("register-output", result);
}

async function encryptFile(event) {
  event.preventDefault();
  const formElement = event.currentTarget;
  const form = new FormData(formElement);
  const upload = formElement.querySelector('input[name="file"]');
  if (!upload.files || !upload.files[0]) throw new Error("A file must be selected");

  const requestBody = new FormData();
  requestBody.append("file", upload.files[0]);
  requestBody.append("access_policy", String(form.get("access_policy") || "").trim());
  const keywords = String(form.get("keywords") || "").trim();
  if (keywords) requestBody.append("keywords", keywords);

  const result = await apiRequest("/encrypt", { method: "POST", body: requestBody });
  $("inspect-file-id").value = result.file_id || "";
  $("inspect-file-hash").value = result.file_hash || "";
  document.querySelector('#partial-decrypt-form input[name="file_id"]').value = result.file_id || "";
  document.querySelector('#final-decrypt-form input[name="file_id"]').value = result.file_id || "";
  // New ciphertext invalidates any previously cached partial decrypt payload.
  $("partial-ciphertext-input").value = "";
  localStorage.removeItem(storageKeys.partialCiphertext);
  localStorage.removeItem(storageKeys.finalPlaintext);
  setOutput("encrypt-output", result);
}

async function generateTrapdoor(event) {
  if (event) event.preventDefault();
  const form = new FormData($("search-form"));
  const secretKey = parseJsonInput($("secret-key-input").value, "User secret key");
  if (secretKey.user_id) {
    localStorage.setItem(storageKeys.activeUserId, String(secretKey.user_id).trim().toLowerCase());
  }
  localStorage.setItem(storageKeys.secretKey, $("secret-key-input").value);
  const payload = {
    keyword: String(form.get("keyword") || "").trim(),
    user_secret_key: secretKey,
  };
  const nonce = String(form.get("nonce") || "").trim();
  const timestamp = String(form.get("timestamp") || "").trim();
  if (nonce) payload.nonce = nonce;
  if (timestamp) payload.timestamp = timestamp;

  const result = await apiRequest("/search/trapdoor", {
    method: "POST",
    body: JSON.stringify(payload),
  });
  setOutput("trapdoor-output", result);
  return result.trapdoor;
}

async function searchFiles(event) {
  event.preventDefault();
  const trapdoor = await generateTrapdoor();
  const result = await apiRequest("/search", {
    method: "POST",
    body: JSON.stringify({ trapdoor }),
  });
  if (result.files && result.files[0] && result.files[0].file_id) {
    $("inspect-file-id").value = result.files[0].file_id;
    document.querySelector('#partial-decrypt-form input[name="file_id"]').value = result.files[0].file_id;
    document.querySelector('#final-decrypt-form input[name="file_id"]').value = result.files[0].file_id;
  }
  setOutput("search-output", result);
}

async function partialDecrypt(event) {
  event.preventDefault();
  const form = new FormData(event.currentTarget);
  const result = await apiRequest("/decrypt/partial", {
    method: "POST",
    body: JSON.stringify({ file_id: String(form.get("file_id") || "").trim() }),
  });
  const serialized = JSON.stringify(result.partial_ciphertext || {}, null, 2);
  $("partial-ciphertext-input").value = serialized;
  localStorage.setItem(storageKeys.partialCiphertext, serialized);
  if (result.partial_ciphertext && result.partial_ciphertext.file_id) {
    document.querySelector('#final-decrypt-form input[name="file_id"]').value = result.partial_ciphertext.file_id;
  }
  setOutput("partial-output", result);
}

async function finalDecrypt(event) {
  event.preventDefault();
  const form = new FormData(event.currentTarget);
  const secretKey = parseJsonInput($("secret-key-input").value, "User secret key");
  const partialCiphertext = parseJsonInput($("partial-ciphertext-input").value, "Partial ciphertext");
  const requestedFileId = String(form.get("file_id") || "").trim();
  const partialFileId = String(partialCiphertext.file_id || "").trim();
  if (partialFileId && requestedFileId && partialFileId !== requestedFileId) {
    throw new Error(`File mismatch: final file_id (${requestedFileId}) != partial file_id (${partialFileId})`);
  }
  const secretUserId = String(secretKey.user_id || "").trim().toLowerCase();
  const partialUserId = String(partialCiphertext.user_id || "").trim().toLowerCase();
  if (secretUserId && partialUserId && secretUserId !== partialUserId) {
    throw new Error(`User mismatch: secret key user_id (${secretUserId}) != partial user_id (${partialUserId})`);
  }
  const result = await apiRequest("/decrypt/final", {
    method: "POST",
    body: JSON.stringify({
      file_id: requestedFileId,
      user_secret_key: secretKey,
      partial_ciphertext: partialCiphertext,
    }),
  });
  if (result.plaintext) localStorage.setItem(storageKeys.finalPlaintext, result.plaintext);
  if (result.file_hash) $("inspect-file-hash").value = result.file_hash;
  setOutput("final-output", result);
}

function downloadPlaintext() {
  const payload = localStorage.getItem(storageKeys.finalPlaintext);
  if (!payload) throw new Error("No decrypted plaintext is stored yet");
  const binary = atob(payload);
  const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
  const blob = new Blob([bytes]);
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = "decrypted-output.bin";
  link.click();
  URL.revokeObjectURL(url);
}

async function inspectUser() {
  const userId = $("inspect-user-id").value.trim() || $("subject-indicator").textContent.trim();
  const result = await apiRequest(`/blockchain/user/${encodeURIComponent(userId)}`);
  setOutput("ledger-output", result);
}

async function inspectFile() {
  const fileId = $("inspect-file-id").value.trim();
  const result = await apiRequest(`/blockchain/file/${encodeURIComponent(fileId)}`);
  setOutput("ledger-output", result);
}

async function verifyFile() {
  const fileId = $("inspect-file-id").value.trim();
  const fileHash = $("inspect-file-hash").value.trim();
  const result = await apiRequest(`/blockchain/verify-file/${encodeURIComponent(fileId)}?file_hash=${encodeURIComponent(fileHash)}`, {
    method: "POST",
  });
  setOutput("ledger-output", result);
}

async function getStats() {
  const result = await apiRequest("/blockchain/stats");
  setOutput("ledger-output", result);
}

async function revokeUser(event) {
  event.preventDefault();
  const form = new FormData(event.currentTarget);
  const userId = String(form.get("user_id") || "").trim();
  const reason = String(form.get("reason") || "").trim() || "administrator-request";
  const result = await apiRequest(`/users/${encodeURIComponent(userId)}/revoke`, {
    method: "POST",
    body: JSON.stringify({ reason }),
  });
  setOutput("revoke-output", result);
}

function bindAction(id, handler) {
  $(id).addEventListener("click", async () => {
    try { await handler(); }
    catch (error) {
      setOutput(
        id === "get-user-record" || id === "get-file-record" || id === "verify-file" || id === "get-stats"
          ? "ledger-output"
          : "connection-output",
        { error: String(error.message || error) },
      );
    }
  });
}

function bindForm(id, handler, outputId) {
  $(id).addEventListener("submit", async (event) => {
    try { await handler(event); }
    catch (error) { setOutput(outputId, { error: String(error.message || error) }); }
  });
}

function init() {
  loadConfig();
  bindAction("save-config", async () => saveConfig());
  bindAction("check-health", checkHealth);
  bindAction("check-setup", checkSetup);
  bindAction("load-secret", async () => {
    $("secret-key-input").value = localStorage.getItem(storageKeys.secretKey) || "";
    setOutput("register-output", { loaded_secret_key: Boolean($("secret-key-input").value) });
  });
  bindAction("generate-trapdoor-only", async () => generateTrapdoor());
  bindAction("download-plaintext", async () => downloadPlaintext());
  bindAction("get-user-record", inspectUser);
  bindAction("get-file-record", inspectFile);
  bindAction("verify-file", verifyFile);
  bindAction("get-stats", getStats);
  bindForm("register-form", registerUser, "register-output");
  bindForm("encrypt-form", encryptFile, "encrypt-output");
  bindForm("search-form", searchFiles, "search-output");
  bindForm("partial-decrypt-form", partialDecrypt, "partial-output");
  bindForm("final-decrypt-form", finalDecrypt, "final-output");
  bindForm("revoke-form", revokeUser, "revoke-output");
}

window.addEventListener("DOMContentLoaded", init);
