//! Smart Clean: finds regenerable data, emulators, caches and similar.
//!
//! Two kinds of rules (see [`rules`]):
//! - **name rules** apply anywhere, with a condition on neighbours or contents:
//!   `target/` only next to a `Cargo.toml`, a virtualenv only if it has `pyvenv.cfg`;
//! - **path rules** match known locations under `$HOME` (and a few absolute ones such
//!   as simulator runtimes in `/Library`): an exact path, every child of a folder (each
//!   cache in `~/Library/Caches`, each simulator), or children with an extension
//!   (`.dmg` in Downloads, `.avd` emulators) or a name prefix (nvm's `v20.11.0`).
//!
//! Name rules are switched off below protected locations (installed tools, app
//! bundles, `~/Library`), and the search never descends into `node_modules`.

mod category;
mod rules;
#[cfg(test)]
mod tests;

pub use category::Category;

use crate::tree::{Entry, NodeId, Tree};
use crate::volume;
use rules::{
    HOME_RULES, KEEP_HOME, Kind, NAME_RULES, PROTECTED_ABS, PROTECTED_HOME, PathRule, SYSTEM_RULES,
};
use std::collections::{HashMap, HashSet};
use std::io;
use std::path::{Path, PathBuf};

/// Something that could be removed.
#[derive(Debug, Clone)]
pub struct Candidate {
    /// Entry in the scanned tree.
    pub id: NodeId,
    /// Absolute path, in the form the scan produced.
    pub path: PathBuf,
    /// Allocated size in bytes.
    pub size: u64,
    /// What it is.
    pub category: Category,
    /// Whether it is a folder.
    pub is_dir: bool,
    /// For project categories: the latest change (Unix seconds) anywhere in the project
    /// outside this candidate, i.e. when someone last worked on it.
    pub project_activity: Option<i64>,
}

impl Candidate {
    /// Safe to remove without looking; see [`Category::is_safe`].
    pub fn is_safe(&self) -> bool {
        self.category.is_safe()
    }
}

/// Rules resolved to absolute paths for one `$HOME`.
struct Rules {
    exact: HashMap<PathBuf, Category>,
    children: HashMap<PathBuf, &'static PathRule>,
    /// Folders that a `Children` rule on their parent must not take whole: they contain
    /// a place with a rule of its own, or are in [`KEEP_HOME`].
    not_whole: HashSet<PathBuf>,
    /// Roots below which name rules do not apply.
    protected: HashSet<PathBuf>,
}

impl Rules {
    /// Every path is registered in both forms (`/Users/x` and
    /// `/System/Volumes/Data/Users/x`), because a boot disk scan reports the latter.
    /// `system` is where [`SYSTEM_RULES`] start: `/`, or a test folder.
    fn new(home: Option<&Path>, system: &Path) -> Self {
        let mut rules = Rules {
            exact: HashMap::new(),
            children: HashMap::new(),
            not_whole: HashSet::new(),
            protected: PROTECTED_ABS
                .iter()
                .flat_map(|p| volume::both_forms(PathBuf::from(p)))
                .collect(),
        };
        for rule in SYSTEM_RULES {
            let relative = rule.path.trim_start_matches('/');
            rules.add(rule, system.join(relative));
        }
        let Some(home) = home else { return rules };
        for rule in HOME_RULES {
            rules.add(rule, home.join(rule.path));
        }
        for p in KEEP_HOME {
            rules.not_whole.extend(volume::both_forms(home.join(p)));
        }
        for p in PROTECTED_HOME {
            rules.protected.extend(volume::both_forms(home.join(p)));
        }
        rules
    }

    fn add(&mut self, rule: &'static PathRule, path: PathBuf) {
        for path in volume::both_forms(path) {
            self.not_whole
                .extend(path.ancestors().skip(1).map(Path::to_path_buf));
            match rule.kind {
                Kind::Exact => {
                    self.exact.insert(path, rule.category);
                }
                Kind::Children | Kind::ChildrenExt(_) | Kind::ChildDirsPrefix(_) => {
                    self.children.insert(path, rule);
                }
            }
        }
    }

    fn is_protected(&self, path: &Path) -> bool {
        // A boot disk scan starts at the data volume; look at it as "/".
        let path = volume::strip_data_volume(path).unwrap_or_else(|| path.to_path_buf());
        self.protected.iter().any(|p| path.starts_with(p))
    }
}

/// Finds cleanup candidates using `$HOME` from the environment. Largest first.
pub fn find(tree: &Tree) -> Vec<Candidate> {
    let home = std::env::var_os("HOME").map(PathBuf::from);
    find_with_home(tree, home.as_deref())
}

/// Like [`find`], with an explicit home folder.
pub fn find_with_home(tree: &Tree, home: Option<&Path>) -> Vec<Candidate> {
    find_with_roots(tree, home, Path::new("/"))
}

/// Like [`find_with_home`], with [`SYSTEM_RULES`] below `system` instead of `/`.
fn find_with_roots(tree: &Tree, home: Option<&Path>, system: &Path) -> Vec<Candidate> {
    let rules = Rules::new(home, system);
    let mut walk = Walk {
        tree,
        rules: &rules,
        out: Vec::new(),
    };
    let root = tree.root();
    let root_path = tree.root_path();
    // A scan that starts inside a protected folder (say ~/.nvm) gets no name rules at all.
    let names = !rules.is_protected(root_path);
    // The root itself is never a candidate, only what is below it.
    for &c in tree.children(root) {
        if let Some(e) = tree.get(c) {
            walk.visit(c, root, root_path, &root_path.join(&e.name), names);
        }
    }
    walk.out.sort_by_key(|c| std::cmp::Reverse(c.size));
    walk.out
}

/// The candidate that `id` is, or is inside of: the entry it starts at and its category.
/// Uses `$HOME` from the environment. Looks only at the way from the root down to `id`,
/// so it is cheap, and agrees with [`find`].
pub fn category_of(tree: &Tree, id: NodeId) -> Option<(NodeId, Category)> {
    let home = std::env::var_os("HOME").map(PathBuf::from);
    category_with_roots(tree, id, home.as_deref(), Path::new("/"))
}

fn category_with_roots(
    tree: &Tree,
    id: NodeId,
    home: Option<&Path>,
    system: &Path,
) -> Option<(NodeId, Category)> {
    let rules = Rules::new(home, system);
    let walk = Walk {
        tree,
        rules: &rules,
        out: Vec::new(),
    };
    let mut names = !rules.is_protected(tree.root_path());
    let mut parent = tree.root();
    let mut parent_path = tree.root_path().to_path_buf();
    for step in tree.ancestors(id).into_iter().skip(1) {
        let e = tree.get(step)?;
        let path = parent_path.join(&e.name);
        names = walk.names_apply(names, e, &path);
        if let Some(category) = walk.classify(step, parent, &parent_path, &path, names) {
            // `find` leaves out empty candidates.
            return (e.size > 0).then_some((step, category));
        }
        if e.is_dir && e.name == "node_modules" {
            return None;
        }
        parent = step;
        parent_path = path;
    }
    None
}

struct Walk<'a> {
    tree: &'a Tree,
    rules: &'a Rules,
    out: Vec<Candidate>,
}

impl Walk<'_> {
    /// Whether name rules apply to `e` at `path`, given whether they do in its parent.
    fn names_apply(&self, in_parent: bool, e: &Entry, path: &Path) -> bool {
        in_parent
            && !self.rules.protected.contains(path)
            // Electron apps ship a package.json and node_modules inside the bundle.
            && !(e.is_dir && is_app_bundle(&e.name))
    }

    /// `names`: whether name rules apply in this part of the tree.
    fn visit(&mut self, id: NodeId, parent: NodeId, parent_path: &Path, path: &Path, names: bool) {
        let Some(e) = self.tree.get(id) else { return };
        let names = self.names_apply(names, e, path);
        if let Some(category) = self.classify(id, parent, parent_path, path, names) {
            if e.size > 0 {
                self.out.push(Candidate {
                    id,
                    path: path.to_path_buf(),
                    size: e.size,
                    category,
                    is_dir: e.is_dir,
                    project_activity: category
                        .is_project()
                        .then(|| self.project_activity(parent, id)),
                });
            }
            return; // a candidate is removed as a whole
        }
        // Everything inside node_modules belongs to installed packages (each has its own
        // package.json and node_modules), never to the project. Without this, parts of
        // global packages would be offered.
        if e.is_dir && e.name == "node_modules" {
            return;
        }
        for &c in self.tree.children(id) {
            if let Some(child) = self.tree.get(c) {
                self.visit(c, id, path, &path.join(&child.name), names);
            }
        }
    }

    fn classify(
        &self,
        id: NodeId,
        parent: NodeId,
        parent_path: &Path,
        path: &Path,
        names: bool,
    ) -> Option<Category> {
        let e = self.tree.get(id)?;
        if let Some(&category) = self.rules.exact.get(path) {
            return Some(category);
        }
        // A folder with a `Children` rule of its own (~/Library/Caches/JetBrains) is
        // not taken whole by its parent's rule (~/Library/Caches); the walk goes on to
        // its children, so the more specific rule wins.
        // Likewise for a folder with a rule deeper inside (~/.cache/huggingface).
        if self.rules.children.contains_key(path) || self.rules.not_whole.contains(path) {
            return None;
        }
        if let Some(rule) = self.rules.children.get(parent_path) {
            let matches = match rule.kind {
                Kind::ChildrenExt(exts) => Path::new(&e.name)
                    .extension()
                    .and_then(|x| x.to_str())
                    .is_some_and(|x| exts.iter().any(|want| want.eq_ignore_ascii_case(x))),
                Kind::ChildDirsPrefix(prefixes) => {
                    e.is_dir && prefixes.iter().any(|p| e.name.starts_with(p))
                }
                Kind::Children | Kind::Exact => true,
            };
            if matches {
                return Some(rule.category);
            }
        }
        if !e.is_dir || !names {
            return None;
        }
        NAME_RULES
            .iter()
            .find(|r| {
                r.name.is_none_or(|n| n == e.name)
                    && (r.sibling.is_empty() || self.has_file(parent, r.sibling))
                    && (r.child.is_empty() || self.has_file(id, r.child))
            })
            .map(|r| r.category)
    }

    /// The newest change in the project folder `project`, ignoring `candidate` (build
    /// output changes on every build, but that is not editing the project).
    fn project_activity(&self, project: NodeId, candidate: NodeId) -> i64 {
        self.tree
            .children(project)
            .iter()
            .filter(|&&c| c != candidate)
            .filter_map(|&c| self.tree.get(c))
            .map(|e| e.newest)
            .max()
            .unwrap_or(0)
    }

    /// Whether folder `dir` directly contains a file with one of `names`.
    fn has_file(&self, dir: NodeId, names: &[&str]) -> bool {
        self.tree.children(dir).iter().any(|&c| {
            self.tree
                .get(c)
                .is_some_and(|e| !e.is_dir && names.contains(&e.name.as_str()))
        })
    }
}

fn is_app_bundle(name: &str) -> bool {
    Path::new(name)
        .extension()
        .is_some_and(|x| x.eq_ignore_ascii_case("app"))
}

/// Permanently deletes a candidate (used by the CLI; the app moves to the Trash).
///
/// # Errors
/// Fails if the path cannot be read or removed, and for categories that only their
/// own tool may remove ([`Category::needs_tool`]).
pub fn delete(c: &Candidate) -> io::Result<()> {
    if c.category.needs_tool() {
        return Err(io::Error::new(
            io::ErrorKind::Unsupported,
            "simulator runtimes are removed with `xcrun simctl runtime delete` \
             or in Xcode → Settings → Platforms",
        ));
    }
    // Never delete through a symlink: lstat, and remove_dir_all does not follow links.
    let m = std::fs::symlink_metadata(&c.path)?;
    if m.is_dir() {
        std::fs::remove_dir_all(&c.path)
    } else {
        std::fs::remove_file(&c.path)
    }
}
