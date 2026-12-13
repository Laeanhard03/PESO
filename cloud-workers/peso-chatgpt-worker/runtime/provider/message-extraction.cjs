'use strict';

function extractChatGPTMessages() {
  const activeRegion = typeof document.querySelector === 'function'
    ? document.querySelector('[role="region"][aria-label="Conversation"]')
    : null;
  const pathname = typeof location !== 'undefined' && location.pathname ? location.pathname : '';
  const conversationRoot = activeRegion || (pathname && pathname !== '/'
    ? (document.querySelector('main') || document)
    : null);
  if (!conversationRoot) {
    return { messages: [], diagnostics: { source: 'no-active-conversation', legacyCount: 0, modernCount: 0, messageRoles: [] } };
  }
  const legacyNodes = Array.from(conversationRoot.querySelectorAll('[data-message-author-role]'));
  if (legacyNodes.length > 0) {
    const messages = legacyNodes.map((node) => {
      const role = node.getAttribute('data-message-author-role') || '';
      const body = node.querySelector('.markdown') || node.querySelector('[class*="markdown"]') || node;
      return { role, text: String(body.innerText || body.textContent || '').trim(), id: node.getAttribute('data-message-id') || node.id || null };
    }).filter((item) => item.role === 'user' || item.role === 'assistant');
    return { messages, diagnostics: { source: 'legacy-role-attribute', legacyCount: legacyNodes.length, modernCount: 0, messageRoles: messages.map((item) => item.role) } };
  }
  const modernNodes = Array.from(conversationRoot.querySelectorAll('[data-user-message-bubble], [data-chatgpt-assistant-response]'));
  const messages = modernNodes.map((node) => {
    const isUser = node.hasAttribute('data-user-message-bubble');
    const role = isUser ? 'user' : 'assistant';
    const body = isUser ? node : (node.querySelector('[data-response-body]') || node.querySelector('.markdown') || node);
    const id = node.getAttribute('data-chatgpt-search-message-ids') ||
      node.getAttribute('data-chatgpt-selection-message-id') ||
      node.getAttribute('data-accepted-prompt-id') || null;
    return { role, text: String(body.innerText || body.textContent || '').trim(), id };
  }).filter((item) => item.text.length > 0);
  return { messages, diagnostics: { source: modernNodes.length ? 'modern-chatgpt-message-attributes' : 'active-conversation-empty', legacyCount: 0, modernCount: modernNodes.length, messageRoles: messages.map((item) => item.role) } };
}

module.exports = { extractChatGPTMessages };