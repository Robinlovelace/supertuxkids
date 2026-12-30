/* Super Tux Kids (STK) - Interactive showcase gallery, native dialog lightbox,
   and standards-based color-scheme toggle (Modern Web Guidance). */

(() => {
  "use strict";

  // 1. Two-state dark/light theme toggle synced with <meta name="color-scheme">
  const metaScheme = document.querySelector('meta[name="color-scheme"]');
  const themeToggle = document.getElementById("theme-toggle");
  const darkQuery = window.matchMedia("(prefers-color-scheme: dark)");

  function getStoredScheme() {
    try {
      const value = localStorage.getItem("color-scheme");
      return value === "light" || value === "dark" ? value : null;
    } catch {
      return null;
    }
  }

  function getActiveMetaScheme() {
    if (!metaScheme) return null;
    const content = metaScheme.content.trim();
    return content === "light" || content === "dark" ? content : null;
  }

  function applyScheme(value) {
    if (!metaScheme) return;
    metaScheme.content = value === "light" || value === "dark" ? value : "light dark";
  }

  if (themeToggle && metaScheme) {
    themeToggle.addEventListener("click", () => {
      const systemScheme = darkQuery.matches ? "dark" : "light";
      const currentRendered = getActiveMetaScheme() ?? systemScheme;
      const target = currentRendered === "dark" ? "light" : "dark";

      if (target === systemScheme) {
        try {
          localStorage.removeItem("color-scheme");
        } catch {
          // Ignore blocked storage; still apply for this session
        }
        applyScheme(null);
      } else {
        try {
          localStorage.setItem("color-scheme", target);
        } catch {
          // Ignore blocked storage; still apply for this session
        }
        applyScheme(target);
      }
    });

    window.addEventListener("storage", (event) => {
      if (event.key === "color-scheme") {
        applyScheme(getStoredScheme());
      }
    });
  }

  // 2. Interactive screenshot switcher + native <dialog> lightbox
  const heroImage = document.getElementById("hero-image");
  const heroTitle = document.getElementById("hero-title");
  const heroDesc = document.getElementById("hero-desc");
  const heroCounter = document.getElementById("hero-counter");
  const stageZoomBtn = document.getElementById("stage-zoom-btn");
  const thumbButtons = Array.from(document.querySelectorAll(".thumb-btn"));

  const lightbox = document.getElementById("lightbox");
  const lightboxTitle = document.getElementById("lightbox-title");
  const lightboxCounter = document.getElementById("lightbox-counter");
  const lightboxImg = document.getElementById("lightbox-img");
  const lightboxDesc = document.getElementById("lightbox-desc");
  const lightboxPrev = document.getElementById("lightbox-prev");
  const lightboxNext = document.getElementById("lightbox-next");

  let activeIndex = 0;

  const slides = thumbButtons.map((btn) => ({
    button: btn,
    full: btn.dataset.full || "",
    width: Number(btn.dataset.width || 1280),
    height: Number(btn.dataset.height || 720),
    title: btn.dataset.title || "",
    desc: btn.dataset.desc || "",
    alt: btn.dataset.alt || "",
  }));

  function renderSlide(index) {
    if (!slides.length) return;
    activeIndex = (index + slides.length) % slides.length;
    const slide = slides[activeIndex];
    const counterText = `${activeIndex + 1} / ${slides.length}`;

    if (heroImage) {
      heroImage.src = slide.full;
      heroImage.width = slide.width;
      heroImage.height = slide.height;
      heroImage.alt = slide.alt;
    }
    if (heroTitle) heroTitle.textContent = slide.title;
    if (heroDesc) heroDesc.textContent = slide.desc;
    if (heroCounter) heroCounter.textContent = counterText;

    slides.forEach((item, idx) => {
      item.button.setAttribute("aria-pressed", idx === activeIndex ? "true" : "false");
    });

    syncLightbox();
  }

  function syncLightbox() {
    if (!slides.length) return;
    const slide = slides[activeIndex];
    const counterText = `${activeIndex + 1} / ${slides.length}`;

    if (lightboxTitle) lightboxTitle.textContent = slide.title;
    if (lightboxCounter) lightboxCounter.textContent = counterText;
    if (lightboxDesc) lightboxDesc.textContent = slide.desc;
    if (lightboxImg) {
      lightboxImg.src = slide.full;
      lightboxImg.width = slide.width;
      lightboxImg.height = slide.height;
      lightboxImg.alt = slide.alt;
    }
  }

  thumbButtons.forEach((btn, idx) => {
    btn.addEventListener("click", () => {
      renderSlide(idx);
    });
  });

  if (stageZoomBtn && lightbox && typeof lightbox.showModal === "function") {
    stageZoomBtn.addEventListener("click", () => {
      syncLightbox();
      lightbox.showModal();
    });
  }

  if (lightboxPrev) {
    lightboxPrev.addEventListener("click", () => renderSlide(activeIndex - 1));
  }

  if (lightboxNext) {
    lightboxNext.addEventListener("click", () => renderSlide(activeIndex + 1));
  }

  if (lightbox) {
    lightbox.addEventListener("keydown", (event) => {
      if (event.key === "ArrowLeft") {
        event.preventDefault();
        renderSlide(activeIndex - 1);
      } else if (event.key === "ArrowRight") {
        event.preventDefault();
        renderSlide(activeIndex + 1);
      }
    });

    lightbox.addEventListener("close", () => {
      lightbox.returnValue = "";
    });

    // Mandatory fallback for browsers without native <dialog closedby="any"> support
    if (!("closedBy" in HTMLDialogElement.prototype)) {
      const outside = (event) => {
        const rect = lightbox.getBoundingClientRect();
        return (
          event.clientX < rect.left ||
          event.clientX > rect.right ||
          event.clientY < rect.top ||
          event.clientY > rect.bottom
        );
      };
      let pressedOutside = false;
      lightbox.addEventListener("pointerdown", (event) => {
        pressedOutside = outside(event);
      });
      lightbox.addEventListener("pointerup", (event) => {
        if (pressedOutside && outside(event)) {
          lightbox.close();
        }
      });
    }
  }
})();
