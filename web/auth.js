// Sign-in with the Cognito login page: authorization code flow with PKCE.
//
// Tokens are kept in memory only. After a page reload the user signs in again,
// usually without typing anything, because the login page remembers the session.

import { config } from "./config.js";

const REDIRECT_URI = `${location.origin}/`;
const PENDING = "sign-in"; // sessionStorage key: state and verifier while on the login page
const REFRESH_MARGIN_MS = 60_000;

let tokens = null; // { id, refresh, expiresAt }

function base64Url(bytes) {
  return btoa(String.fromCharCode(...bytes))
    .replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

const randomString = () => base64Url(crypto.getRandomValues(new Uint8Array(32)));

export async function signIn() {
  const state = randomString();
  const verifier = randomString();
  sessionStorage.setItem(PENDING, JSON.stringify({ state, verifier }));
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
  location.assign(`${config.loginUrl}/oauth2/authorize?${new URLSearchParams({
    client_id: config.clientId,
    response_type: "code",
    scope: "openid",
    redirect_uri: REDIRECT_URI,
    state,
    code_challenge: base64Url(new Uint8Array(digest)),
    code_challenge_method: "S256",
  })}`);
}

// Finish the sign-in if the login page just sent the user back. True when signed in.
export async function completeSignIn() {
  const params = new URLSearchParams(location.search);
  const pending = JSON.parse(sessionStorage.getItem(PENDING) ?? "null");
  sessionStorage.removeItem(PENDING);
  if (!params.has("code") && !params.has("error")) return false;

  history.replaceState(null, "", "/"); // the code must not stay in the address bar
  if (params.has("error") || !pending || params.get("state") !== pending.state) {
    throw new Error("Sign-in failed. Try again.");
  }
  await requestTokens({
    grant_type: "authorization_code",
    code: params.get("code"),
    redirect_uri: REDIRECT_URI,
    code_verifier: pending.verifier,
  });
  return true;
}

async function requestTokens(body) {
  const response = await fetch(`${config.loginUrl}/oauth2/token`, {
    method: "POST",
    body: new URLSearchParams({ client_id: config.clientId, ...body }),
  });
  if (!response.ok) throw new Error("Sign-in failed. Try again.");
  const result = await response.json();
  tokens = {
    id: result.id_token,
    refresh: result.refresh_token ?? tokens?.refresh,
    expiresAt: Date.now() + result.expires_in * 1000,
  };
}

// A valid ID token, or null when the user has to sign in again.
export async function idToken() {
  if (tokens && Date.now() > tokens.expiresAt - REFRESH_MARGIN_MS) {
    try {
      await requestTokens({ grant_type: "refresh_token", refresh_token: tokens.refresh });
    } catch {
      tokens = null;
    }
  }
  return tokens?.id ?? null;
}

// For display only. The API checks the token itself.
export function username() {
  const payload = tokens.id.split(".")[1].replaceAll("-", "+").replaceAll("_", "/");
  const bytes = Uint8Array.from(atob(payload), (c) => c.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(bytes))["cognito:username"];
}

export async function signOut() {
  const refresh = tokens?.refresh;
  tokens = null;
  if (refresh) {
    await fetch(`${config.loginUrl}/oauth2/revoke`, {
      method: "POST",
      body: new URLSearchParams({ client_id: config.clientId, token: refresh }),
    }).catch(() => {}); // sign out of the login page anyway
  }
  location.assign(`${config.loginUrl}/logout?${new URLSearchParams({
    client_id: config.clientId,
    logout_uri: REDIRECT_URI,
  })}`);
}
