// SPANTHER site: header state, mobile menu, hero gaze reel, mailto form.
(function () {
  var top = document.getElementById("top");
  var onScroll = function () { top.classList.toggle("scrolled", window.scrollY > 40); };
  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });

  var burger = top.querySelector(".burger");
  var nav = document.getElementById("nav");
  burger.addEventListener("click", function () {
    var open = nav.classList.toggle("open");
    burger.setAttribute("aria-expanded", String(open));
    if (open) top.classList.add("scrolled"); else onScroll();
  });
  nav.addEventListener("click", function (e) {
    if (e.target.tagName === "A") { nav.classList.remove("open"); burger.setAttribute("aria-expanded", "false"); }
  });

  // Hero: the ring travels to a target, fills while the gaze dwells, pops, next shot.
  var reel = document.getElementById("reel");
  var gaze = document.getElementById("gaze");
  var still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (reel && gaze && !still) {
    var shots = reel.querySelectorAll(".shot");
    var i = 0;
    var aim = function (shot) {
      gaze.style.left = shot.dataset.x + "%";
      gaze.style.top = shot.dataset.y + "%";
    };
    var cycle = function () {
      gaze.classList.remove("dwell", "pop");
      void gaze.offsetWidth;
      aim(shots[i]);
      setTimeout(function () { gaze.classList.add("dwell"); }, 950);
      setTimeout(function () { gaze.classList.add("pop"); }, 2900);
      setTimeout(function () {
        shots[i].classList.remove("is-on");
        i = (i + 1) % shots.length;
        shots[i].classList.add("is-on");
        cycle();
      }, 3600);
    };
    cycle();
  }

  // Contact form: compose an email in the visitor's own mail app.
  var form = document.getElementById("contact-form");
  if (form) {
    form.addEventListener("submit", function (e) {
      e.preventDefault();
      var f = form.elements;
      var body = [f.name.value, f.org.value, f.who.value, "", f.msg.value].filter(function (s, k) { return s || k === 3; }).join("\n");
      location.href = "mailto:" + form.dataset.email + "?subject=" + encodeURIComponent(form.dataset.subject) + "&body=" + encodeURIComponent(body);
    });
  }
})();
