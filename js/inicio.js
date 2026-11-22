/* Portada del Club Náutico: lleva al link único en la nube (el redirect ya ocurre en index.html). Aquí solo el tema. */
(function () {
  'use strict';
  var $ = function (id) { return document.getElementById(id); };
  function pintaTema() {
    var claro = document.documentElement.getAttribute('data-theme') === 'light';
    $('tema-txt').textContent = claro ? 'Tema oscuro' : 'Tema claro';
    $('tema').setAttribute('aria-label', claro ? 'Cambiar a tema oscuro' : 'Cambiar a tema claro');
  }
  $('tema').addEventListener('click', function () {
    var t = document.documentElement.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
    document.documentElement.setAttribute('data-theme', t);
    try { localStorage.setItem('club-inicio-tema', t); } catch (e) {}
    var m = document.querySelector('meta[name="theme-color"]');
    if (m) m.setAttribute('content', t === 'light' ? '#F3F6FC' : '#060A12');
    pintaTema();
  });
  pintaTema();
})();