(() => {
  const match = /^\/(track|artist|room|playlist)\/([a-zA-Z0-9]+)$/.exec(location.pathname);
  if (!match) return;
  const [, type, id] = match;
  const shared = (type === 'track' || type === 'playlist') && id === 'shared';
  const valid = type === 'room' ? id.length === 6 : shared
    ? /^#[A-Za-z0-9_-]+$/.test(location.hash) && location.href.length <= 32768
    : /^[1-9][0-9]{0,17}$/.test(id);
  const [title, description] = {
    room: ['Слушать вместе', 'Код комнаты — ' + id.toUpperCase() + '. Введи имя в FlowLy и подтверди вход.'],
    artist: ['Исполнитель', 'Открой профиль исполнителя и посмотри его треки и альбомы.'],
    playlist: ['Плейлист', 'Посмотри треки в FlowLy и сохрани копию в своей библиотеке.'],
    track: ['Трек', 'Открой трек в FlowLy, чтобы послушать его или добавить в плейлист.']
  }[type];
  document.body.classList.add('share');
  document.querySelector('h1').textContent = valid ? title : 'Ссылка повреждена';
  document.title = document.querySelector('h1').textContent + ' · FlowLy';
  document.querySelector('section p').textContent = valid ? description : 'Попроси отправителя прислать полную ссылку.';
  if (!valid) return;
  const button = document.querySelector('.cta');
  const install = document.createElement('a');
  install.href = '/download';
  install.className = 'install';
  install.textContent = 'Скачать для Android';
  button.after(install);
  button.textContent = 'Открыть в FlowLy';
  const path = 'flowly-751a7.web.app' + location.pathname + (shared ? location.hash : '');
  button.href = 'intent://' + path + '#Intent;scheme=https;package=com.blinkk.flowly;end';
})();
