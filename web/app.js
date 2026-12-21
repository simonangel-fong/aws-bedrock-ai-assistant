import { completeSignIn, idToken, signIn, signOut, username } from "./auth.js";
import { renderMarkdown } from "./markdown.js";

const $ = (id) => document.getElementById(id);
let sessionId = null;

function show(view) {
  $("welcome").hidden = view !== "welcome";
  $("chat").hidden = view !== "chat";
  $("account").hidden = view !== "chat";
}

function showError(id, message) {
  $(id).textContent = message ?? "";
  $(id).hidden = !message;
}

function askToSignIn(message) {
  show("welcome");
  showError("sign-in-error", message);
}

function addMessage(kind, content) {
  const node = document.createElement("div");
  node.className = `message ${kind}`;
  node.append(content);
  $("messages").append(node);
  return node;
}

function addAnswer(body) {
  const node = addMessage("assistant", renderMarkdown(body.answer));
  const addLine = (className, text) => {
    const line = document.createElement("p");
    line.className = className;
    line.textContent = text;
    node.append(line);
  };
  if (body.truncated) addLine("notice", "This answer was cut off. Ask for the rest.");
  if (body.notice) addLine("notice", body.notice);
  if (body.citations.length) {
    addLine("sources", `Sources: ${body.citations.map((c) => `${c.id} ${c.title}`).join(", ")}`);
  }
  return node;
}

async function postQuestion(token, message) {
  const failed = "The assistant can't be reached. Try again.";
  let response;
  try {
    response = await fetch("/api/chat", {
      method: "POST",
      headers: { Authorization: token, "Content-Type": "application/json" },
      body: JSON.stringify({ message, session_id: sessionId }),
    });
  } catch {
    throw new Error(failed);
  }
  const body = await response.json().catch(() => ({}));
  if (response.status === 429) throw new Error("Too many requests. Wait a moment and try again.");
  if (!response.ok) throw new Error(body.error ?? failed);
  return body;
}

async function ask(event) {
  event.preventDefault();
  const message = $("question").value.trim();
  if (!message || $("send").disabled) return;

  const token = await idToken();
  if (!token) return askToSignIn("Your session has ended. Sign in again.");

  showError("ask-error");
  $("examples").hidden = true;
  $("send").disabled = $("new-chat").disabled = true;
  $("question").value = "";
  const question = addMessage("user", message);
  const waiting = addMessage("assistant waiting", "Checking the runbooks…");
  waiting.scrollIntoView({ block: "end" });
  try {
    const body = await postQuestion(token, message);
    sessionId = body.session_id;
    waiting.remove();
    addAnswer(body);
    question.scrollIntoView({ block: "start" });
  } catch (error) {
    // Give the question back, so it can be sent again.
    waiting.remove();
    question.remove();
    if (!$("question").value) $("question").value = message;
    $("examples").hidden = $("messages").childElementCount > 0;
    showError("ask-error", error.message);
  } finally {
    $("send").disabled = $("new-chat").disabled = false;
    $("question").focus();
  }
}

function newChat() {
  sessionId = null;
  $("messages").replaceChildren();
  $("examples").hidden = false;
  showError("ask-error");
  $("question").focus();
}

async function start() {
  $("sign-in").addEventListener("click", signIn);
  $("sign-out").addEventListener("click", signOut);
  $("new-chat").addEventListener("click", newChat);
  $("ask").addEventListener("submit", ask);
  $("question").addEventListener("keydown", (event) => {
    // Enter sends, Shift+Enter adds a line. isComposing: Enter that confirms IME input.
    if (event.key === "Enter" && !event.shiftKey && !event.isComposing) ask(event);
  });
  for (const example of $("examples").querySelectorAll("button")) {
    example.addEventListener("click", () => {
      $("question").value = example.textContent;
      $("question").focus();
    });
  }

  try {
    if (await completeSignIn()) {
      $("username").textContent = username();
      show("chat");
      $("question").focus();
    } else {
      askToSignIn();
    }
  } catch (error) {
    askToSignIn(error.message);
  }
}

start();
