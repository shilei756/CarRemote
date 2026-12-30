/* ============================================================
   CarRemote Web · 车旁小羊精灵接入片段（app.js）
   把下面三段分别贴到 app.js 对应位置即可
   ============================================================ */

/* ---------- ① 初始化：放在 enterApp() 里（登录成功进入 App 之后） ---------- */

function initMascot() {
  if (window.mascot) return;           // 防重复
  const layer = document.getElementById('mascotLayer');
  if (!layer) return;
  window.mascot = new CarMascot({
    container: layer,
    image: 'mascot_lamb.png',
    theme: 'auto',                      // 跟随系统深浅色
    tankCapacityL: 50                   // 油箱容积(L)，用于把「升」换算成百分比
  });
  window.mascot.start();
  if (window.S && S.status) window.mascot.setStatus(S.status);
}

// 登录成功后调用（enterApp() 末尾）
// initMascot();


/* ---------- ② 同步车况：在 renderStatus() 末尾调用 ---------- */

// renderStatus() 的最后一行加：
// if (window.mascot) window.mascot.setStatus(S.status);


/* ---------- ③ 可选：接天气（没有天气模块就别接） ---------- */

// 用法一：手动指定
// window.mascot && window.mascot.setWeather('rain');   // clear/cloudy/overcast/fog/rain/snow

// 用法二：Open-Meteo 免 key 接口（按车定位或城市坐标）
// CarMascotTip.fetchWeather(39.9042, 116.4074).then(w => {
//   if (w && w.kind) window.mascot && window.mascot.setWeather(w.kind);
// });


/* ---------- ④ 可选：按车型覆盖油箱容积 ---------- */

// window.mascot && window.mascot.setTankCapacity(55);


/* ---------- ⑤ 可选：弹层打开时暂停小羊，避免穿透到遮罩上 ---------- */

// function openSheet() { window.mascot && window.mascot.stop(); }
// function closeSheet() { window.mascot && window.mascot.start(); }
