<script lang="ts">
  import { onMount } from "svelte";
  import { invoke } from "@tauri-apps/api/core";
  import { open } from "@tauri-apps/plugin-dialog";
  import { openPath } from "@tauri-apps/plugin-opener";

  import CounterPanel from "$lib/CounterPanel.svelte";
  import InventoryPanel from "$lib/InventoryPanel.svelte";

  import {
    DATA_CHANGED_EVENT,
    notifyDataChanged
  } from "$lib/appEvents";

  type Project = {
    id: number;
    name: string;
    craft_type: string;
    status: string;
    created_at: string;
  };

  type Pattern = {
    id: number;
    project_id: number;
    display_name: string;
    file_path: string;
    file_type: string;
    current_page: number;
    last_position_note: string;
    last_viewed_at: string;
    metadata_json: string;
  };

  let projects: Project[] = [];

  let selectedProjectId = "";
  let selectedProject: Project | null = null;

  /*
   * This is deliberately separate from selectedProject.
   *
   * Selecting something in the left pane does not immediately
   * replace the counter on the right. The user explicitly presses
   * "Open Counter".
   */
  let counterProject: Project | null = null;

  let name = "";
  let craftType = "knitting";

  /*
   * Pattern selected while creating a new project.
   * It is not written to the database until Create Project is pressed.
   */
  let newPatternPath = "";
  let newPatternName = "";

  let showInventory = false;

  let error = "";
  let busy = false;

  $: activeProjects = projects.filter(
    (project) => project.status === "active"
  );

  /*
   * ------------------------------------------------------------
   * Projects
   * ------------------------------------------------------------
   */

  async function loadProjects() {
    try {
      projects = await invoke<Project[]>("list_projects");

      /*
       * If the selected project disappeared or was finished/deleted,
       * clear the selection.
       */
      if (
        selectedProject &&
        !projects.some(
          (project) =>
            project.id === selectedProject?.id &&
            project.status === "active"
        )
      ) {
        selectedProject = null;
        selectedProjectId = "";
      }

      /*
       * Do the same for the counter project.
       */
      if (
        counterProject &&
        !projects.some(
          (project) =>
            project.id === counterProject?.id &&
            project.status === "active"
        )
      ) {
        counterProject = null;
      }
    } catch (e) {
      console.error("Failed to load projects:", e);
      error = String(e);
    }
  }

  function handleProjectSelection() {
    const id = Number(selectedProjectId);

    selectedProject =
      activeProjects.find((project) => project.id === id) ?? null;
  }

  async function setSelectedProjectActive(project: Project) {
    await invoke("set_active_project", {
      projectId: project.id
    });

    notifyDataChanged();
  }

  /*
   * ------------------------------------------------------------
   * New project pattern
   * ------------------------------------------------------------
   */

  async function choosePattern() {
    error = "";

    try {
      const selected = await open({
        multiple: false,
        directory: false,
        filters: [
          {
            name: "Pattern files",
            extensions: ["pdf", "png", "jpg", "jpeg"]
          }
        ]
      });

      if (!selected || Array.isArray(selected)) {
        return;
      }

      newPatternPath = selected;

      /*
       * Handle both Linux "/" and Windows "\" paths.
       */
      newPatternName =
        selected.split(/[\\/]/).pop() || "Pattern";
    } catch (e) {
      console.error("Failed to choose pattern:", e);
      error = String(e);
    }
  }

  function clearSelectedPattern() {
    newPatternPath = "";
    newPatternName = "";
  }

  /*
   * ------------------------------------------------------------
   * Create project
   * ------------------------------------------------------------
   */

  async function createProject() {
    error = "";

    if (!name.trim()) {
      error = "Project name is required.";
      return;
    }

    busy = true;

    try {
      const project = await invoke<Project>("create_project", {
        name: name.trim(),
        craftType
      });

      await invoke("set_active_project", {
        projectId: project.id
      });

      /*
       * Add the selected pattern to the newly created project.
       *
       * This assumes your existing add_pattern command uses the same
       * arguments currently used by PatternPanel.svelte.
       */
      if (newPatternPath) {
        const extension =
          newPatternPath
            .split(".")
            .pop()
            ?.toLowerCase() || "";

        await invoke("add_pattern", {
          projectId: project.id,
          displayName: newPatternName,
          filePath: newPatternPath,
          fileType: extension
        });
      }

      /*
       * Create the two standard counters.
       *
       * If your Rust create_counter command uses different argument
       * names, this is the one section we may need to adjust after
       * seeing CounterPanel.svelte / commands.rs.
       */
      await invoke("create_counter", {
        projectId: project.id,
        label: "Row",
        counterType: "row"
      });

      await invoke("create_counter", {
        projectId: project.id,
        label: "Repeat",
        counterType: "repeat"
      });

      name = "";
      newPatternPath = "";
      newPatternName = "";

      await loadProjects();

      selectedProjectId = String(project.id);
      selectedProject = project;

      notifyDataChanged();
    } catch (e) {
      console.error("Failed to create project:", e);
      error = String(e);
    } finally {
      busy = false;
    }
  }

  /*
   * ------------------------------------------------------------
   * Open pattern
   * ------------------------------------------------------------
   */

  async function openProjectPattern() {
    error = "";

    if (!selectedProject) {
      error = "Select a project first.";
      return;
    }

    try {
      await setSelectedProjectActive(selectedProject);

      const patterns = await invoke<Pattern[]>("list_patterns", {
        projectId: selectedProject.id
      });

      if (patterns.length === 0) {
        error = "This project does not have a pattern.";
        return;
      }

      await openPath(patterns[0].file_path);
    } catch (e) {
      console.error("Failed to open pattern:", e);
      error = String(e);
    }
  }

  /*
   * ------------------------------------------------------------
   * Open counter
   * ------------------------------------------------------------
   */

  async function openProjectCounter() {
    error = "";

    if (!selectedProject) {
      error = "Select a project first.";
      return;
    }

    try {
      await setSelectedProjectActive(selectedProject);

      /*
       * Assign a fresh object reference so Svelte reliably remounts
       * the counter when switching projects.
       */
      counterProject = { ...selectedProject };
    } catch (e) {
      console.error("Failed to open counter:", e);
      error = String(e);
    }
  }

  /*
   * ------------------------------------------------------------
   * Finish project
   * ------------------------------------------------------------
   *
   * This marks the project as finished rather than permanently
   * deleting its database history.
   */

  async function finishProject() {
    error = "";

    if (!selectedProject) {
      error = "Select a project first.";
      return;
    }

    const project = selectedProject;

    const confirmed = confirm(
      `Finish "${project.name}"? It will be removed from the active project list.`
    );

    if (!confirmed) {
      return;
    }

    busy = true;

    try {
      await invoke("update_project", {
        projectId: project.id,
        name: project.name,
        craftType: project.craft_type,
        status: "finished"
      });

      if (counterProject?.id === project.id) {
        counterProject = null;
      }

      selectedProject = null;
      selectedProjectId = "";

      notifyDataChanged();

      await loadProjects();
    } catch (e) {
      console.error("Failed to finish project:", e);
      error = String(e);
    } finally {
      busy = false;
    }
  }

  /*
   * ------------------------------------------------------------
   * Inventory
   * ------------------------------------------------------------
   */

  function openInventory() {
    showInventory = true;
  }

  function closeInventory() {
    showInventory = false;
  }

  /*
   * ------------------------------------------------------------
   * Lifecycle
   * ------------------------------------------------------------
   */

  onMount(() => {
    loadProjects();

    window.addEventListener(DATA_CHANGED_EVENT, loadProjects);

    return () => {
      window.removeEventListener(
        DATA_CHANGED_EVENT,
        loadProjects
      );
    };
  });
</script>

{#if showInventory}
  <div class="inventory-view">
    <header class="inventory-header">
      <button
        class="back-button"
        type="button"
        on:click={closeInventory}
      >
        ← Back
      </button>

      <h1>Inventory</h1>
    </header>

    <div class="inventory-content">
      <InventoryPanel />
    </div>
  </div>
{:else}
  <div class="cyberdeck">
    <!-- ======================================
         LEFT HALF
         ====================================== -->

    <main class="home-pane">
      <header class="app-header">
        <h1>Craft Companion</h1>

        <button
          class="inventory-button"
          type="button"
          on:click={openInventory}
        >
          Inventory
        </button>
      </header>

      <!-- New Project -->

      <section class="panel new-project">
        <h2>New Project</h2>

        <form on:submit|preventDefault={createProject}>
          <div class="new-project-row">
            <input
              class="project-name-input"
              bind:value={name}
              placeholder="Project name"
              aria-label="Project name"
            />

            <select
              class="craft-select"
              bind:value={craftType}
              aria-label="Craft type"
            >
              <option value="knitting">Knitting</option>
              <option value="crochet">Crochet</option>
              <option value="cross_stitch">
                Cross stitch
              </option>
              <option value="sewing">Sewing</option>
              <option value="other">Other</option>
            </select>
          </div>

          <div class="pattern-row">
            <button
              type="button"
              class="secondary-button"
              on:click={choosePattern}
            >
              Add Pattern
            </button>

            {#if newPatternName}
              <span
                class="selected-pattern"
                title={newPatternPath}
              >
                {newPatternName}
              </span>

              <button
                type="button"
                class="remove-pattern"
                title="Remove selected pattern"
                aria-label="Remove selected pattern"
                on:click={clearSelectedPattern}
              >
                ×
              </button>
            {/if}
          </div>

          <button
            class="create-button"
            type="submit"
            disabled={busy}
          >
            {busy ? "Working..." : "Create Project"}
          </button>
        </form>
      </section>

      <!-- Existing Project -->

      <section class="panel project-panel">
        <h2>Project</h2>

        {#if activeProjects.length === 0}
          <p class="empty-message">
            No active projects.
          </p>
        {:else}
          <select
            class="project-select"
            bind:value={selectedProjectId}
            on:change={handleProjectSelection}
            aria-label="Select project"
          >
            <option value="">
              Select project...
            </option>

            {#each activeProjects as project}
              <option value={String(project.id)}>
                {project.name}
              </option>
            {/each}
          </select>
        {/if}

        {#if selectedProject}
          <div class="selected-project-info">
            <strong>{selectedProject.name}</strong>

            <span>
              {selectedProject.craft_type.replace("_", " ")}
            </span>
          </div>

          <div class="project-actions">
            <button
              type="button"
              class="primary-action"
              on:click={openProjectPattern}
            >
              Open Pattern
            </button>

            <button
              type="button"
              class="primary-action"
              on:click={openProjectCounter}
            >
              Open Counter
            </button>

            <button
              type="button"
              class="finish-button"
              disabled={busy}
              on:click={finishProject}
            >
              Finish
            </button>
          </div>
        {/if}
      </section>

      {#if error}
        <div class="error-message">
          {error}
        </div>
      {/if}
    </main>

    <!-- ======================================
         RIGHT HALF
         ====================================== -->

    <aside class="counter-pane">
      {#if counterProject}
        <header class="counter-header">
          <div>
            <span class="counter-heading">
              Counter
            </span>

            <h2>{counterProject.name}</h2>
          </div>

          <button
            type="button"
            class="close-counter"
            title="Close counter"
            aria-label="Close counter"
            on:click={() => (counterProject = null)}
          >
            ×
          </button>
        </header>

        <div class="counter-content">
          {#key counterProject.id}
            <CounterPanel
              projectId={counterProject.id}
            />
          {/key}
        </div>
      {:else}
        <div class="counter-empty">
          <div>
            <h2>Counter</h2>

            <p>
              Select a project and choose
              <strong>Open Counter</strong>.
            </p>
          </div>
        </div>
      {/if}
    </aside>
  </div>
{/if}

<style>
  /*
   * =========================================
   * Main 800 × 480 Cyberdeck Layout
   * =========================================
   */

  .cyberdeck {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      minmax(0, 1fr);

    width: 100%;
    height: calc(100vh - 0.7rem);
    min-height: 0;

    overflow: hidden;

    border: 1px solid var(--border);
    border-radius: 14px;

    background: rgba(31, 27, 36, 0.55);

    box-shadow: var(--shadow);
  }

  /*
   * =========================================
   * Left Pane
   * =========================================
   */

  .home-pane {
    display: flex;
    flex-direction: column;

    min-width: 0;
    min-height: 0;

    padding: 0.65rem;

    gap: 0.55rem;

    overflow-y: auto;
    overflow-x: hidden;
  }

  .app-header {
    display: flex;
    align-items: center;
    justify-content: space-between;

    min-width: 0;

    gap: 0.5rem;
  }

  .app-header h1 {
    margin: 0;

    font-size: 1.3rem;
    line-height: 1;
  }

  .inventory-button {
    flex-shrink: 0;

    margin: 0;

    padding: 0.5rem 0.8rem;

    font-size: 0.9rem;
  }

  /*
   * =========================================
   * Panels
   * =========================================
   */

  .panel {
    width: 100%;
    min-width: 0;

    padding: 0.6rem;

    border: 1px solid var(--border);
    border-radius: 11px;

    background: var(--panel);
  }

  .panel h2 {
    margin: 0 0 0.4rem;

    font-size: 1rem;
  }

  /*
   * =========================================
   * New Project
   * =========================================
   */

  .new-project-row {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      110px;

    gap: 0.4rem;
  }

  .project-name-input,
  .craft-select,
  .project-select {
    min-width: 0;

    margin: 0;
    padding: 0.48rem 0.55rem;

    border-radius: 8px;

    font-size: 0.9rem;
  }

  .pattern-row {
    display: flex;
    align-items: center;

    min-width: 0;

    margin-top: 0.4rem;

    gap: 0.35rem;
  }

  .pattern-row button {
    margin: 0;
  }

  .secondary-button {
    flex-shrink: 0;

    padding: 0.48rem 0.65rem;

    font-size: 0.85rem;
  }

  .selected-pattern {
    min-width: 0;
    flex: 1;

    overflow: hidden;

    color: var(--text-muted);

    font-size: 0.82rem;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .remove-pattern {
    flex-shrink: 0;

    width: 30px;
    height: 30px;

    margin: 0;
    padding: 0;

    background: rgba(255, 255, 255, 0.08);

    font-size: 1.2rem;
  }

  .create-button {
    width: 100%;

    margin: 0.4rem 0 0;
    padding: 0.5rem;

    font-size: 0.9rem;
  }

  /*
   * =========================================
   * Project Selection
   * =========================================
   */

  .project-select {
    width: 100%;
  }

  .selected-project-info {
    display: flex;
    align-items: center;
    justify-content: space-between;

    min-width: 0;

    margin-top: 0.4rem;

    gap: 0.5rem;
  }

  .selected-project-info strong {
    min-width: 0;

    overflow: hidden;

    font-size: 0.95rem;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .selected-project-info span {
    flex-shrink: 0;

    color: var(--text-muted);

    font-size: 0.75rem;

    text-transform: capitalize;
  }

  .project-actions {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      minmax(0, 1fr)
      auto;

    margin-top: 0.4rem;

    gap: 0.35rem;
  }

  .project-actions button {
    min-width: 0;

    margin: 0;
    padding: 0.52rem 0.35rem;

    font-size: 0.82rem;
  }

  .primary-action {
    background:
      linear-gradient(
        135deg,
        #5c496f,
        #765d8d
      );
  }

  .finish-button {
    background: rgba(255, 141, 141, 0.18);

    color: var(--danger);

    border: 1px solid rgba(255, 141, 141, 0.3);
  }

  .empty-message {
    margin: 0;

    font-size: 0.85rem;
  }

  /*
   * =========================================
   * Error
   * =========================================
   */

  .error-message {
    padding: 0.45rem 0.6rem;

    border: 1px solid rgba(255, 141, 141, 0.3);
    border-radius: 8px;

    background: rgba(255, 141, 141, 0.1);

    color: var(--danger);

    font-size: 0.8rem;
  }

  /*
   * =========================================
   * Right Counter Pane
   * =========================================
   */

  .counter-pane {
    display: flex;
    flex-direction: column;

    min-width: 0;
    min-height: 0;

    padding: 0.65rem;

    overflow: hidden;

    border-left: 1px solid var(--border);

    background: rgba(31, 27, 36, 0.35);
  }

  .counter-header {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;

    flex-shrink: 0;

    margin-bottom: 0.4rem;

    gap: 0.5rem;
  }

  .counter-heading {
    display: block;

    margin-bottom: 0.1rem;

    color: var(--text-muted);

    font-size: 0.7rem;
    font-weight: 700;

    letter-spacing: 0.08em;

    text-transform: uppercase;
  }

  .counter-header h2 {
    margin: 0;

    font-size: 1.15rem;
  }

  .close-counter {
    flex-shrink: 0;

    width: 32px;
    height: 32px;

    margin: 0;
    padding: 0;

    background: rgba(255, 255, 255, 0.08);

    font-size: 1.25rem;
  }

  .counter-content {
    flex: 1;

    min-width: 0;
    min-height: 0;

    overflow-y: auto;
    overflow-x: hidden;
  }

  .counter-empty {
    display: flex;
    align-items: center;
    justify-content: center;

    flex: 1;

    min-width: 0;
    min-height: 0;

    padding: 1rem;

    text-align: center;
  }

  .counter-empty h2 {
    margin-bottom: 0.4rem;

    font-size: 1.25rem;
  }

  .counter-empty p {
    max-width: 240px;

    margin: 0;

    font-size: 0.9rem;
  }

  /*
   * =========================================
   * Inventory View
   * =========================================
   */

  .inventory-view {
    display: flex;
    flex-direction: column;

    width: 100%;
    height: calc(100vh - 0.7rem);

    min-width: 0;
    min-height: 0;

    overflow: hidden;

    border: 1px solid var(--border);
    border-radius: 14px;

    background: var(--panel);

    box-shadow: var(--shadow);
  }

  .inventory-header {
    display: flex;
    align-items: center;

    flex-shrink: 0;

    padding: 0.55rem 0.7rem;

    gap: 0.75rem;

    border-bottom: 1px solid var(--border);
  }

  .inventory-header h1 {
    margin: 0;

    font-size: 1.25rem;
  }

  .back-button {
    margin: 0;

    padding: 0.45rem 0.7rem;
  }

  .inventory-content {
    flex: 1;

    min-width: 0;
    min-height: 0;

    padding: 0.65rem;

    overflow-y: auto;
    overflow-x: hidden;
  }

  /*
   * =========================================
   * Disabled Controls
   * =========================================
   */

  button:disabled {
    cursor: default;

    opacity: 0.55;
  }

  /*
   * =========================================
   * Larger Desktop
   *
   * Keep the cyberdeck concept but prevent it
   * becoming excessively wide.
   * =========================================
   */

  @media (min-width: 1100px) {
    .cyberdeck,
    .inventory-view {
      max-width: 1200px;

      margin: 0 auto;
    }
  }

  /*
   * =========================================
   * Mobile fallback
   *
   * The Raspberry Pi is 800px wide, so it does
   * NOT hit this breakpoint. This is only for
   * genuinely narrow mobile displays.
   * =========================================
   */

  @media (max-width: 650px) {
    .cyberdeck {
      display: block;

      height: auto;
      min-height: 100vh;

      overflow: visible;
    }

    .home-pane,
    .counter-pane {
      width: 100%;

      overflow: visible;
    }

    .counter-pane {
      min-height: 420px;

      border-top: 1px solid var(--border);
      border-left: none;
    }

    .new-project-row {
      grid-template-columns: 1fr;
    }

    .project-actions {
      grid-template-columns: 1fr;
    }
  }
</style>