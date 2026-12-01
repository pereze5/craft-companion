<script lang="ts">
  import "../app.css";
  import { onMount } from "svelte";
  import { getCurrentWindow } from "@tauri-apps/api/window";

  /*
   * F11 toggles full-screen (the app starts full-screen
   * on the small cyberdeck screen; see src-tauri/src/lib.rs).
   */
  onMount(() => {
    async function handleKeydown(event: KeyboardEvent) {
      if (event.key !== "F11") {
        return;
      }

      event.preventDefault();

      try {
        const appWindow = getCurrentWindow();
        const isFullscreen = await appWindow.isFullscreen();
        await appWindow.setFullscreen(!isFullscreen);
      } catch (e) {
        console.error("Failed to toggle full-screen:", e);
      }
    }

    window.addEventListener("keydown", handleKeydown);

    return () => {
      window.removeEventListener("keydown", handleKeydown);
    };
  });
</script>

<slot />
