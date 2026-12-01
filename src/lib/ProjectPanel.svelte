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

  let selectedProject: Project | null = null;
  let counterProject: Project | null = null;

  let name = "";
  let craftType = "knitting";

  let newPatternPath = "";
  let newPatternName = "";

  let showInventory = false;
  let showNewProject = false;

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

      if (
        selectedProject &&
        !projects.some(
          (project) =>
            project.id === selectedProject?.id &&
            project.status === "active"
        )
      ) {
        selectedProject = null;
      }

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

  async function selectProject(project: Project) {
    error = "";

    selectedProject = project;

    try {
      await invoke("set_active_project", {
        projectId: project.id
      });

      notifyDataChanged();
    } catch (e) {
      console.error("Failed to select project:", e);
      error = String(e);
    }
  }

  async function setSelectedProjectActive(project: Project) {
    await invoke("set_active_project", {
      projectId: project.id
    });

    notifyDataChanged();
  }

  /*
   * ------------------------------------------------------------
   * New Project View
   * ------------------------------------------------------------
   */

  function openNewProject() {
    error = "";
    showNewProject = true;
  }

  function cancelNewProject() {
    showNewProject = false;

    name = "";
    craftType = "knitting";

    newPatternPath = "";
    newPatternName = "";

    error = "";
  }

  /*
   * ------------------------------------------------------------
   * New Project Pattern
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
            extensions: [
              "pdf",
              "png",
              "jpg",
              "jpeg"
            ]
          }
        ]
      });

      if (!selected || Array.isArray(selected)) {
        return;
      }

      newPatternPath = selected;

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
   * Create Project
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
      const project = await invoke<Project>(
        "create_project",
        {
          name: name.trim(),
          craftType
        }
      );

      await invoke("set_active_project", {
        projectId: project.id
      });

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
       * Every project starts with the two standard
       * counters used by the cyberdeck counter view.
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
      craftType = "knitting";

      newPatternPath = "";
      newPatternName = "";

      showNewProject = false;

      await loadProjects();

      selectedProject =
        projects.find(
          (item) => item.id === project.id
        ) ?? project;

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
   * Open Pattern
   * ------------------------------------------------------------
   */

  async function openProjectPattern() {
    error = "";

    if (!selectedProject) {
      error = "Select a project first.";
      return;
    }

    try {
      await setSelectedProjectActive(
        selectedProject
      );

      const patterns = await invoke<Pattern[]>(
        "list_patterns",
        {
          projectId: selectedProject.id
        }
      );

      if (patterns.length === 0) {
        error =
          "This project does not have a pattern.";
        return;
      }

      await openPath(patterns[0].file_path);
    } catch (e) {
      console.error(
        "Failed to open pattern:",
        e
      );

      error = String(e);
    }
  }

  /*
   * ------------------------------------------------------------
   * Open Counter
   * ------------------------------------------------------------
   */

  async function openProjectCounter() {
    error = "";

    if (!selectedProject) {
      error = "Select a project first.";
      return;
    }

    try {
      await setSelectedProjectActive(
        selectedProject
      );

      /*
       * Fresh object reference ensures the keyed
       * CounterPanel remounts when changing projects.
       */
      counterProject = {
        ...selectedProject
      };
    } catch (e) {
      console.error(
        "Failed to open counter:",
        e
      );

      error = String(e);
    }
  }

  /*
   * ------------------------------------------------------------
   * Finish Project
   * ------------------------------------------------------------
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

      if (
        counterProject?.id === project.id
      ) {
        counterProject = null;
      }

      selectedProject = null;

      notifyDataChanged();

      await loadProjects();
    } catch (e) {
      console.error(
        "Failed to finish project:",
        e
      );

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

    window.addEventListener(
      DATA_CHANGED_EVENT,
      loadProjects
    );

    return () => {
      window.removeEventListener(
        DATA_CHANGED_EVENT,
        loadProjects
      );
    };
  });
</script>

{#if showInventory}

  <!-- ==========================================
       INVENTORY VIEW
       ========================================== -->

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

    <!-- ==========================================
         LEFT HALF
         ========================================== -->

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

      {#if showNewProject}

        <!-- ======================================
             NEW PROJECT MODE
             ====================================== -->

        <section class="new-project-view">

          <div class="section-header">
            <h2>New Project</h2>

            <button
              type="button"
              class="cancel-top-button"
              on:click={cancelNewProject}
              disabled={busy}
            >
              ×
            </button>
          </div>

          <form
            class="new-project-form"
            on:submit|preventDefault={createProject}
          >

            <div class="form-row">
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
                <option value="knitting">
                  Knitting
                </option>

                <option value="crochet">
                  Crochet
                </option>

                <option value="cross_stitch">
                  Cross stitch
                </option>

                <option value="sewing">
                  Sewing
                </option>

                <option value="other">
                  Other
                </option>
              </select>
            </div>

            <div class="pattern-picker">

              <button
                type="button"
                class="pattern-button"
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

              {:else}

                <span class="no-pattern">
                  No pattern selected
                </span>

              {/if}
            </div>

            <div class="creation-actions">

              <button
                type="submit"
                class="create-button"
                disabled={busy}
              >
                {busy
                  ? "Creating..."
                  : "Create Project"}
              </button>

              <button
                type="button"
                class="cancel-button"
                disabled={busy}
                on:click={cancelNewProject}
              >
                Cancel
              </button>

            </div>

          </form>

          {#if error}
            <div class="error-message">
              {error}
            </div>
          {/if}

        </section>

      {:else}

        <!-- ======================================
             NORMAL PROJECT MODE
             ====================================== -->

        <section class="projects-section">

          <div class="section-header">
            <h2>Projects</h2>

            <span class="project-count">
              {activeProjects.length} active
            </span>
          </div>

          <div class="project-grid">

            {#each activeProjects.slice(0, 6) as project}

              <button
                type="button"
                class="project-button"
                class:selected={
                  selectedProject?.id === project.id
                }
                title={project.name}
                on:click={() =>
                  selectProject(project)}
              >
                <span class="project-button-name">
                  {project.name}
                </span>
              </button>

            {/each}

            <button
              type="button"
              class="project-button new-button"
              on:click={openNewProject}
            >
              <span class="new-symbol">+</span>
              <span>New</span>
            </button>

          </div>

          {#if activeProjects.length === 0}
            <p class="empty-message">
              No active projects. Create one to
              get started.
            </p>
          {/if}

          {#if activeProjects.length > 6}
            <p class="more-projects-message">
              {activeProjects.length - 6}
              more active
              {activeProjects.length - 6 === 1
                ? "project"
                : "projects"}.
            </p>
          {/if}

        </section>

        <!-- ======================================
             SELECTED PROJECT
             ====================================== -->

        <section class="selected-section">

          {#if selectedProject}

            <div class="selected-heading">

              <div class="selected-title">
                <span class="selected-label">
                  Selected
                </span>

                <strong
                  title={selectedProject.name}
                >
                  {selectedProject.name}
                </strong>
              </div>

              <span class="craft-type">
                {selectedProject.craft_type
                  .replace("_", " ")}
              </span>

            </div>

            <div class="project-actions">

              <button
                type="button"
                class="action-button"
                on:click={openProjectPattern}
              >
                Pattern
              </button>

              <button
                type="button"
                class="action-button counter-action"
                on:click={openProjectCounter}
              >
                Counter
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

          {:else}

            <div class="nothing-selected">
              Select a project above.
            </div>

          {/if}

        </section>

        {#if error}
          <div class="error-message">
            {error}
          </div>
        {/if}

      {/if}

    </main>

    <!-- ==========================================
         RIGHT HALF
         ========================================== -->

    <aside class="counter-pane">

      {#if counterProject}

        <header class="counter-header">

          <div class="counter-title-block">

            <span class="counter-heading">
              Counter
            </span>

            <h2 title={counterProject.name}>
              {counterProject.name}
            </h2>

          </div>

          <button
            type="button"
            class="close-counter"
            title="Close counter"
            aria-label="Close counter"
            on:click={() =>
              (counterProject = null)}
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
              Select a project and press
              <strong>Counter</strong>.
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
   * 800 × 480 CYBERDECK
   * =========================================
   */

  .cyberdeck {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      minmax(0, 1fr);

    width: 100%;
    height: calc(100vh - 0.7rem);

    min-width: 0;
    min-height: 0;

    overflow: hidden;

    border: 1px solid var(--border);
    border-radius: 14px;

    background: rgba(31, 27, 36, 0.55);

    box-shadow: var(--shadow);
  }

  /*
   * =========================================
   * LEFT PANE
   * =========================================
   */

  .home-pane {
    display: flex;
    flex-direction: column;

    min-width: 0;
    min-height: 0;

    padding: 0.55rem;

    gap: 0.45rem;

    /*
     * Deliberately no scrolling on the normal
     * cyberdeck home screen.
     */
    overflow: hidden;
  }

  /*
   * =========================================
   * APP HEADER
   * =========================================
   */

  .app-header {
    display: flex;
    align-items: center;
    justify-content: space-between;

    flex-shrink: 0;

    min-width: 0;

    gap: 0.45rem;
  }

  .app-header h1 {
    min-width: 0;

    margin: 0;

    overflow: hidden;

    font-size: 1.2rem;
    line-height: 1;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .inventory-button {
    flex-shrink: 0;

    margin: 0;
    padding: 0.42rem 0.65rem;

    font-size: 0.8rem;
  }

  /*
   * =========================================
   * COMMON SECTION HEADER
   * =========================================
   */

  .section-header {
    display: flex;
    align-items: center;
    justify-content: space-between;

    min-width: 0;

    gap: 0.4rem;
  }

  .section-header h2 {
    margin: 0;

    font-size: 0.9rem;
    line-height: 1;
  }

  /*
   * =========================================
   * PROJECT LIST
   * =========================================
   */

  .projects-section {
    flex-shrink: 0;

    min-width: 0;

    padding: 0.5rem;

    border: 1px solid var(--border);
    border-radius: 10px;

    background: var(--panel);
  }

  .project-count {
    color: var(--text-muted);

    font-size: 0.68rem;
  }

  .project-grid {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      minmax(0, 1fr);

    margin-top: 0.4rem;

    gap: 0.32rem;
  }

  .project-button {
    display: flex;
    align-items: center;
    justify-content: center;

    min-width: 0;
    height: 40px;

    margin: 0;
    padding: 0.35rem 0.45rem;

    overflow: hidden;

    border: 1px solid
      rgba(255, 255, 255, 0.1);

    border-radius: 8px;

    background:
      rgba(255, 255, 255, 0.055);

    color: var(--text);

    font-size: 0.8rem;
    font-weight: 650;

    text-align: center;
  }

  .project-button:hover {
    background:
      rgba(255, 255, 255, 0.1);
  }

  .project-button.selected {
    border-color: #ffb14d;

    background:
      rgba(255, 177, 77, 0.18);

    color: #ffd89b;
  }

  .project-button-name {
    min-width: 0;

    overflow: hidden;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .new-button {
    gap: 0.25rem;

    border-style: dashed;

    color: var(--text-muted);
  }

  .new-symbol {
    font-size: 1.1rem;
    font-weight: 700;
    line-height: 1;
  }

  .empty-message {
    margin: 0.35rem 0 0;

    color: var(--text-muted);

    font-size: 0.72rem;
  }

  .more-projects-message {
    margin: 0.3rem 0 0;

    color: var(--text-muted);

    font-size: 0.68rem;

    text-align: right;
  }

  /*
   * =========================================
   * SELECTED PROJECT
   * =========================================
   */

  .selected-section {
    flex-shrink: 0;

    min-width: 0;

    padding: 0.5rem;

    border: 1px solid var(--border);
    border-radius: 10px;

    background: var(--panel);
  }

  .selected-heading {
    display: flex;
    align-items: center;
    justify-content: space-between;

    min-width: 0;

    gap: 0.5rem;
  }

  .selected-title {
    display: flex;
    align-items: baseline;

    min-width: 0;

    gap: 0.4rem;
  }

  .selected-label {
    flex-shrink: 0;

    color: var(--text-muted);

    font-size: 0.65rem;
    font-weight: 700;

    letter-spacing: 0.06em;

    text-transform: uppercase;
  }

  .selected-title strong {
    min-width: 0;

    overflow: hidden;

    font-size: 0.88rem;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .craft-type {
    flex-shrink: 0;

    color: var(--text-muted);

    font-size: 0.65rem;

    text-transform: capitalize;
  }

  /*
   * =========================================
   * PROJECT ACTIONS
   * =========================================
   */

  .project-actions {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      minmax(0, 1fr)
      minmax(0, 0.72fr);

    margin-top: 0.4rem;

    gap: 0.3rem;
  }

  .project-actions button {
    min-width: 0;

    margin: 0;
    padding: 0.45rem 0.25rem;

    border-radius: 7px;

    font-size: 0.76rem;
  }

  .action-button {
    background:
      linear-gradient(
        135deg,
        #5c496f,
        #765d8d
      );
  }

  .counter-action {
    background:
      linear-gradient(
        135deg,
        #735331,
        #a56d31
      );
  }

  .finish-button {
    border: 1px solid
      rgba(255, 141, 141, 0.3);

    background:
      rgba(255, 141, 141, 0.13);

    color: var(--danger);
  }

  .nothing-selected {
    display: flex;
    align-items: center;

    min-height: 38px;

    color: var(--text-muted);

    font-size: 0.75rem;
  }

  /*
   * =========================================
   * NEW PROJECT MODE
   * =========================================
   */

  .new-project-view {
    flex: 1;

    min-width: 0;
    min-height: 0;

    padding: 0.55rem;

    overflow-y: auto;
    overflow-x: hidden;

    border: 1px solid var(--border);
    border-radius: 10px;

    background: var(--panel);
  }

  .cancel-top-button {
    flex-shrink: 0;

    width: 30px;
    height: 30px;

    margin: 0;
    padding: 0;

    background:
      rgba(255, 255, 255, 0.08);

    font-size: 1.15rem;
  }

  .new-project-form {
    margin-top: 0.55rem;
  }

  .form-row {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      105px;

    gap: 0.35rem;
  }

  .project-name-input,
  .craft-select {
    min-width: 0;

    margin: 0;
    padding: 0.5rem;

    border-radius: 8px;

    font-size: 0.82rem;
  }

  /*
   * =========================================
   * PATTERN PICKER
   * =========================================
   */

  .pattern-picker {
    display: flex;
    align-items: center;

    min-width: 0;

    margin-top: 0.45rem;

    gap: 0.35rem;
  }

  .pattern-button {
    flex-shrink: 0;

    margin: 0;
    padding: 0.48rem 0.6rem;

    font-size: 0.78rem;
  }

  .selected-pattern,
  .no-pattern {
    min-width: 0;
    flex: 1;

    overflow: hidden;

    color: var(--text-muted);

    font-size: 0.72rem;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .remove-pattern {
    flex-shrink: 0;

    width: 28px;
    height: 28px;

    margin: 0;
    padding: 0;

    background:
      rgba(255, 255, 255, 0.08);

    font-size: 1rem;
  }

  /*
   * =========================================
   * CREATE / CANCEL
   * =========================================
   */

  .creation-actions {
    display: grid;

    grid-template-columns:
      minmax(0, 1fr)
      auto;

    margin-top: 0.45rem;

    gap: 0.35rem;
  }

  .creation-actions button {
    margin: 0;
    padding: 0.5rem 0.65rem;

    font-size: 0.8rem;
  }

  .create-button {
    background:
      linear-gradient(
        135deg,
        #5c496f,
        #765d8d
      );
  }

  .cancel-button {
    background:
      rgba(255, 255, 255, 0.07);
  }

  /*
   * =========================================
   * ERRORS
   * =========================================
   */

  .error-message {
    flex-shrink: 0;

    padding: 0.38rem 0.5rem;

    overflow: hidden;

    border: 1px solid
      rgba(255, 141, 141, 0.3);

    border-radius: 7px;

    background:
      rgba(255, 141, 141, 0.1);

    color: var(--danger);

    font-size: 0.7rem;
  }

  /*
   * =========================================
   * RIGHT COUNTER PANE
   * =========================================
   */

  .counter-pane {
    display: flex;
    flex-direction: column;

    min-width: 0;
    min-height: 0;

    padding: 0.55rem;

    overflow: hidden;

    border-left:
      1px solid var(--border);

    background:
      rgba(31, 27, 36, 0.35);
  }

  .counter-header {
    display: flex;
    align-items: flex-start;
    justify-content: space-between;

    flex-shrink: 0;

    margin-bottom: 0.35rem;

    gap: 0.45rem;
  }

  .counter-title-block {
    min-width: 0;
  }

  .counter-heading {
    display: block;

    margin-bottom: 0.08rem;

    color: var(--text-muted);

    font-size: 0.62rem;
    font-weight: 700;

    letter-spacing: 0.08em;

    text-transform: uppercase;
  }

  .counter-header h2 {
    min-width: 0;

    margin: 0;

    overflow: hidden;

    font-size: 1rem;

    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .close-counter {
    flex-shrink: 0;

    width: 30px;
    height: 30px;

    margin: 0;
    padding: 0;

    background:
      rgba(255, 255, 255, 0.08);

    font-size: 1.15rem;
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
    margin: 0 0 0.35rem;

    font-size: 1.15rem;
  }

  .counter-empty p {
    max-width: 230px;

    margin: 0;

    color: var(--text-muted);

    font-size: 0.82rem;
  }

  /*
   * =========================================
   * INVENTORY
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

    padding: 0.5rem 0.65rem;

    gap: 0.65rem;

    border-bottom:
      1px solid var(--border);
  }

  .inventory-header h1 {
    margin: 0;

    font-size: 1.15rem;
  }

  .back-button {
    margin: 0;
    padding: 0.4rem 0.65rem;

    font-size: 0.8rem;
  }

  .inventory-content {
    flex: 1;

    min-width: 0;
    min-height: 0;

    padding: 0.55rem;

    overflow-y: auto;
    overflow-x: hidden;
  }

  /*
   * =========================================
   * DISABLED
   * =========================================
   */

  button:disabled {
    cursor: default;
    opacity: 0.55;
  }

  /*
   * =========================================
   * LARGE DESKTOP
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
   * MOBILE FALLBACK
   *
   * 800px Raspberry Pi display does not hit
   * this breakpoint.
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

      border-top:
        1px solid var(--border);

      border-left: none;
    }

    .project-grid {
      grid-template-columns: 1fr;
    }

    .form-row {
      grid-template-columns: 1fr;
    }

    .project-actions {
      grid-template-columns: 1fr;
    }
  }
</style>