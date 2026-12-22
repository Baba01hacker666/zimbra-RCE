<?php
/**
 * Single-File PHP File Manager (PHP 5.3 - 8.x Compatible)
 * Features: Login, UI/UX, Material Icons, Edit, Preview, Rename, Chmod, Zip/Unzip, Upload/Download, SysInfo
 */

// Error reporting (turn off display_errors in production)
error_reporting(E_ALL & ~E_NOTICE & ~E_DEPRECATED & ~E_STRICT);
ini_set('display_errors', 0);

// ================= CONFIGURATION =================
$FM_CONFIG = array(
    // Change this password immediately!
    'password' => 'admin123', 
    // Root directory to manage (default: directory where this script sits)
    'root_dir' => dirname(__FILE__),
    // Session name
    'session_name' => 'fm_php_session'
);
// =================================================

// Start Session
session_name($FM_CONFIG['session_name']);
if (!isset($_SESSION)) {
    session_start();
}

// ---------- PHP 5/7/8 Compatibility Helpers ----------
function fm_get($arr, $key, $default = '') {
    return isset($arr[$key]) ? $arr[$key] : $default;
}

function fm_safe_compare($known, $user) {
    if (function_exists('hash_equals')) {
        return hash_equals($known, $user);
    }
    if (strlen($known) !== strlen($user)) return false;
    $res = 0;
    for ($i = 0; $i < strlen($known); $i++) {
        $res |= ord($known[$i]) ^ ord($user[$i]);
    }
    return $res === 0;
}

function fm_format_bytes($bytes, $precision = 2) {
    $units = array('B', 'KB', 'MB', 'GB', 'TB');
    $bytes = max($bytes, 0);
    $pow = floor(($bytes ? log($bytes) : 0) / log(1024));
    $pow = min($pow, count($units) - 1);
    $bytes /= pow(1024, $pow);
    return round($bytes, $precision) . ' ' . $units[$pow];
}

function fm_get_perms($path) {
    $perms = @fileperms($path);
    if ($perms === false) return '0000';
    return substr(sprintf('%o', $perms), -4);
}

function fm_rrmdir($dir) {
    if (!file_exists($dir)) return true;
    if (!is_dir($dir)) return @unlink($dir);
    foreach (scandir($dir) as $item) {
        if ($item == '.' || $item == '..') continue;
        if (!fm_rrmdir($dir . DIRECTORY_SEPARATOR . $item)) return false;
    }
    return @rmdir($dir);
}

function fm_zip_folder($source, $destination) {
    if (!extension_loaded('zip') || !file_exists($source)) return false;
    $zip = new ZipArchive();
    if (!$zip->open($destination, ZipArchive::CREATE | ZipArchive::OVERWRITE)) return false;
    $source = realpath($source);
    if (is_dir($source) === true) {
        $files = new RecursiveIteratorIterator(
            new RecursiveDirectoryIterator($source),
            RecursiveIteratorIterator::SELF_FIRST
        );
        foreach ($files as $file) {
            $file = str_replace('\\', '/', $file);
            if (in_array(substr($file, strrpos($file, '/') + 1), array('.', '..'))) continue;
            $filePath = realpath($file);
            $relativePath = substr($filePath, strlen($source) + 1);
            if (is_dir($filePath) === true) {
                $zip->addEmptyDir($relativePath . '/');
            } else if (is_file($filePath) === true) {
                $zip->addFile($filePath, $relativePath);
            }
        }
    } else if (is_file($source) === true) {
        $zip->addFile($source, basename($source));
    }
    return $zip->close();
}

// ---------- Authentication Logic ----------
$login_error = '';
if (isset($_GET['action']) && $_GET['action'] === 'logout') {
    $_SESSION = array();
    session_destroy();
    header('Location: ' . $_SERVER['PHP_SELF']);
    exit;
}

if (isset($_POST['fm_login_pass'])) {
    $entered = fm_get($_POST, 'fm_login_pass', '');
    $expected = $FM_CONFIG['password'];
    if (fm_safe_compare(hash('sha256', $expected), hash('sha256', $entered))) {
        $_SESSION['fm_logged_in'] = true;
        header('Location: ' . $_SERVER['PHP_SELF']);
        exit;
    } else {
        $login_error = 'Invalid password. Please try again.';
    }
}

// Show Login Page if not authenticated
if (empty($_SESSION['fm_logged_in'])) {
?>
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Login - File Manager</title>
<link href="https://fonts.googleapis.com/icon?family=Material+Icons" rel="stylesheet">
<style>
    * { box-sizing: border-box; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
    body { background: #0f172a; color: #f8fafc; display: flex; align-items: center; justify-content: center; height: 100vh; margin: 0; }
    .login-card { background: #1e293b; padding: 2.5rem; border-radius: 12px; width: 100%; max-width: 380px; box-shadow: 0 20px 25px -5px rgba(0,0,0,0.4); border: 1px solid #334155; }
    .login-header { text-align: center; margin-bottom: 1.5rem; }
    .login-header .material-icons { font-size: 48px; color: #38bdf8; }
    .login-header h2 { margin: 0.5rem 0 0; font-weight: 600; font-size: 1.4rem; }
    input[type="password"] { width: 100%; padding: 0.75rem 1rem; border-radius: 8px; border: 1px solid #475569; background: #0f172a; color: #fff; font-size: 1rem; margin-bottom: 1rem; outline: none; }
    input[type="password"]:focus { border-color: #38bdf8; }
    button { width: 100%; padding: 0.75rem; border-radius: 8px; border: none; background: #0284c7; color: #fff; font-size: 1rem; font-weight: 600; cursor: pointer; transition: background 0.2s; }
    button:hover { background: #0369a1; }
    .error { background: #7f1d1d; color: #fecaca; padding: 0.75rem; border-radius: 6px; font-size: 0.875rem; margin-bottom: 1rem; text-align: center; }
</style>
</head>
<body>
    <div class="login-card">
        <div class="login-header">
            <span class="material-icons">folder_shared</span>
            <h2>File Manager</h2>
        </div>
        <?php if ($login_error): ?>
            <div class="error"><?php echo htmlspecialchars($login_error); ?></div>
        <?php endif; ?>
        <form method="post">
            <input type="password" name="fm_login_pass" placeholder="Enter Password" required autofocus>
            <button type="submit">Sign In</button>
        </form>
    </div>
</body>
</html>
<?php
    exit;
}

// ---------- Path Security & Current Directory ----------
$root_dir = realpath($FM_CONFIG['root_dir']);
$rel_path = trim(fm_get($_GET, 'p', ''), '/\\');
$rel_path = str_replace(array('..', "\0"), '', $rel_path);
$current_dir = realpath($root_dir . DIRECTORY_SEPARATOR . $rel_path);

if ($current_dir === false || strpos($current_dir, $root_dir) !== 0) {
    $current_dir = $root_dir;
    $rel_path = '';
} else {
    $rel_path = trim(str_replace($root_dir, '', $current_dir), '/\\');
}

function fm_url($path = '', $extra = '') {
    $url = $_SERVER['PHP_SELF'] . '?p=' . urlencode(str_replace('\\', '/', $path));
    if ($extra) $url .= '&' . $extra;
    return $url;
}

// ---------- Actions (POST/GET Handlers) ----------
$message = fm_get($_SESSION, 'fm_msg', '');
$msg_type = fm_get($_SESSION, 'fm_msg_type', 'info');
unset($_SESSION['fm_msg'], $_SESSION['fm_msg_type']);

function fm_redirect($msg = '', $type = 'success', $path = null) {
    global $rel_path;
    if ($msg) {
        $_SESSION['fm_msg'] = $msg;
        $_SESSION['fm_msg_type'] = $type;
    }
    $target = ($path === null) ? $rel_path : $path;
    header('Location: ' . fm_url($target));
    exit;
}

// 1. Download File
if (isset($_GET['dl'])) {
    $file = basename(fm_get($_GET, 'dl'));
    $full = $current_dir . DIRECTORY_SEPARATOR . $file;
    if (is_file($full) && is_readable($full)) {
        header('Content-Description: File Transfer');
        header('Content-Type: application/octet-stream');
        header('Content-Disposition: attachment; filename="' . basename($full) . '"');
        header('Expires: 0');
        header('Cache-Control: must-revalidate');
        header('Pragma: public');
        header('Content-Length: ' . filesize($full));
        if (ob_get_level()) ob_end_clean();
        readfile($full);
        exit;
    } else {
        fm_redirect('File not found or unreadable.', 'error');
    }
}

// 2. Preview Image Raw Output
if (isset($_GET['raw'])) {
    $file = basename(fm_get($_GET, 'raw'));
    $full = $current_dir . DIRECTORY_SEPARATOR . $file;
    if (is_file($full)) {
        $ext = strtolower(pathinfo($full, PATHINFO_EXTENSION));
        $mimes = array(
            'jpg' => 'image/jpeg', 'jpeg' => 'image/jpeg', 'png' => 'image/png',
            'gif' => 'image/gif', 'webp' => 'image/webp', 'svg' => 'image/svg+xml'
        );
        $mime = isset($mimes[$ext]) ? $mimes[$ext] : 'application/octet-stream';
        header('Content-Type: ' . $mime);
        readfile($full);
        exit;
    }
    exit;
}

// 3. Delete Item
if (isset($_GET['del'])) {
    $item = basename(fm_get($_GET, 'del'));
    $full = $current_dir . DIRECTORY_SEPARATOR . $item;
    if (file_exists($full) && $full !== $root_dir) {
        if (fm_rrmdir($full)) fm_redirect("Deleted: $item");
        else fm_redirect("Failed to delete: $item", 'error');
    }
}

// 4. Zip Item
if (isset($_GET['zip'])) {
    if (!class_exists('ZipArchive')) {
        fm_redirect('PHP ZipArchive extension is not enabled on this server.', 'error');
    }
    $item = basename(fm_get($_GET, 'zip'));
    $full = $current_dir . DIRECTORY_SEPARATOR . $item;
    $dest = $full . '.zip';
    if (file_exists($full)) {
        if (fm_zip_folder($full, $dest)) fm_redirect("Created archive: $item.zip");
        else fm_redirect("Failed to create zip archive.", 'error');
    }
}

// 5. Unzip Item
if (isset($_GET['unzip'])) {
    if (!class_exists('ZipArchive')) {
        fm_redirect('PHP ZipArchive extension is not enabled on this server.', 'error');
    }
    $item = basename(fm_get($_GET, 'unzip'));
    $full = $current_dir . DIRECTORY_SEPARATOR . $item;
    if (is_file($full)) {
        $zip = new ZipArchive();
        if ($zip->open($full) === true) {
            $zip->extractTo($current_dir);
            $zip->close();
            fm_redirect("Extracted: $item");
        } else {
            fm_redirect("Failed to open zip file.", 'error');
        }
    }
}

// 6. POST Actions
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $action = fm_get($_POST, 'action');

    // Upload Files
    if ($action === 'upload' && isset($_FILES['files'])) {
        $count = 0;
        $files = $_FILES['files'];
        if (is_array($files['name'])) {
            for ($i = 0; $i < count($files['name']); $i++) {
                if ($files['error'][$i] === UPLOAD_ERR_OK) {
                    $name = basename($files['name'][$i]);
                    if (@move_uploaded_file($files['tmp_name'][$i], $current_dir . DIRECTORY_SEPARATOR . $name)) {
                        $count++;
                    }
                }
            }
        }
        fm_redirect("Uploaded $count file(s).");
    }

    // Create Folder
    if ($action === 'mkdir') {
        $name = basename(trim(fm_get($_POST, 'name')));
        if ($name && !file_exists($current_dir . DIRECTORY_SEPARATOR . $name)) {
            if (@mkdir($current_dir . DIRECTORY_SEPARATOR . $name, 0755)) fm_redirect("Folder '$name' created.");
            else fm_redirect("Failed to create folder.", 'error');
        }
    }

    // Create File
    if ($action === 'mkfile') {
        $name = basename(trim(fm_get($_POST, 'name')));
        if ($name && !file_exists($current_dir . DIRECTORY_SEPARATOR . $name)) {
            if (@file_put_contents($current_dir . DIRECTORY_SEPARATOR . $name, '') !== false) fm_redirect("File '$name' created.");
            else fm_redirect("Failed to create file.", 'error');
        }
    }

    // Rename
    if ($action === 'rename') {
        $old = basename(fm_get($_POST, 'old_name'));
        $new = basename(trim(fm_get($_POST, 'new_name')));
        if ($old && $new && file_exists($current_dir . DIRECTORY_SEPARATOR . $old)) {
            if (@rename($current_dir . DIRECTORY_SEPARATOR . $old, $current_dir . DIRECTORY_SEPARATOR . $new)) {
                fm_redirect("Renamed '$old' to '$new'.");
            } else {
                fm_redirect("Rename failed.", 'error');
            }
        }
    }

    // Chmod
    if ($action === 'chmod') {
        $item = basename(fm_get($_POST, 'item'));
        $mode_str = trim(fm_get($_POST, 'mode'));
        $full = $current_dir . DIRECTORY_SEPARATOR . $item;
        if (preg_match('/^[0-7]{3,4}$/', $mode_str) && file_exists($full)) {
            if (@chmod($full, octdec($mode_str))) fm_redirect("Permissions updated to $mode_str for $item.");
            else fm_redirect("Failed to change permissions.", 'error');
        } else {
            fm_redirect("Invalid permission format (use e.g. 0755 or 0644).", 'error');
        }
    }

    // Save File Edit
    if ($action === 'save_file') {
        $item = basename(fm_get($_POST, 'item'));
        $content = fm_get($_POST, 'content', '');
        $full = $current_dir . DIRECTORY_SEPARATOR . $item;
        if (is_file($full)) {
            if (@file_put_contents($full, $content) !== false) fm_redirect("Saved changes to $item.");
            else fm_redirect("Failed to save file (check permissions).", 'error');
        }
    }
}

// ---------- Edit File View ----------
$edit_file = '';
$edit_content = '';
if (isset($_GET['edit'])) {
    $ef = basename(fm_get($_GET, 'edit'));
    $full = $current_dir . DIRECTORY_SEPARATOR . $ef;
    if (is_file($full) && is_readable($full)) {
        $edit_file = $ef;
        $edit_content = file_get_contents($full);
    }
}

// ---------- Read Directory Contents ----------
$items = @scandir($current_dir);
if ($items === false) $items = array();
$folders = array();
$files = array();

foreach ($items as $item) {
    if ($item === '.' || $item === '..') continue;
    $full = $current_dir . DIRECTORY_SEPARATOR . $item;
    if (is_dir($full)) $folders[] = $item;
    else $files[] = $item;
}
natcasesort($folders);
natcasesort($files);

// ---------- System Information ----------
$disk_total = @disk_total_space($current_dir);
$disk_free = @disk_free_space($current_dir);
$disk_used = ($disk_total && $disk_free) ? ($disk_total - $disk_free) : 0;
$disk_pct = ($disk_total > 0) ? round(($disk_used / $disk_total) * 100, 1) : 0;
$sys_uname = php_uname('s') . ' ' . php_uname('r') . ' (' . php_uname('m') . ')';
$image_exts = array('jpg', 'jpeg', 'png', 'gif', 'webp', 'svg');
?>
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>File Manager - <?php echo $rel_path ? htmlspecialchars($rel_path) : 'Root'; ?></title>
<link href="https://fonts.googleapis.com/icon?family=Material+Icons" rel="stylesheet">
<style>
    :root {
        --bg: #0f172a; --surface: #1e293b; --surface-hover: #334155;
        --border: #334155; --text: #f1f5f9; --text-muted: #94a3b8;
        --primary: #38bdf8; --primary-hover: #0284c7;
        --danger: #ef4444; --success: #22c55e; --warning: #f59e0b;
    }
    * { box-sizing: border-box; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
    body { margin: 0; background: var(--bg); color: var(--text); font-size: 14px; }
    a { color: var(--primary); text-decoration: none; }
    .material-icons { font-size: 18px; vertical-align: middle; }

    /* Header & SysInfo */
    .topbar { background: var(--surface); border-bottom: 1px solid var(--border); padding: 0.75rem 1.5rem; display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 1rem; }
    .brand { display: flex; align-items: center; gap: 0.5rem; font-size: 1.15rem; font-weight: 700; color: var(--text); }
    .brand .material-icons { color: var(--primary); font-size: 24px; }
    .sysinfo { background: #131c2e; border-bottom: 1px solid var(--border); padding: 0.5rem 1.5rem; font-size: 12px; color: var(--text-muted); display: flex; gap: 1.5rem; flex-wrap: wrap; align-items: center; }
    .sysinfo span strong { color: var(--text); }

    /* Layout Container */
    .container { max-width: 1280px; margin: 1.5rem auto; padding: 0 1rem; }

    /* Breadcrumbs & Toolbar */
    .toolbar { display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 0.75rem; margin-bottom: 1rem; }
    .breadcrumbs { background: var(--surface); padding: 0.5rem 1rem; border-radius: 8px; border: 1px solid var(--border); display: flex; align-items: center; flex-wrap: wrap; gap: 0.25rem; }
    .actions-bar { display: flex; gap: 0.5rem; flex-wrap: wrap; }
    .btn { background: var(--surface); color: var(--text); border: 1px solid var(--border); padding: 0.45rem 0.85rem; border-radius: 6px; cursor: pointer; display: inline-flex; align-items: center; gap: 0.35rem; font-size: 13px; font-weight: 500; transition: all 0.15s; }
    .btn:hover { background: var(--surface-hover); }
    .btn-primary { background: var(--primary-hover); border-color: var(--primary-hover); color: #fff; }
    .btn-primary:hover { background: #0369a1; }
    .btn-danger { color: #fca5a5; }
    .btn-danger:hover { background: #7f1d1d; color: #fff; border-color: #7f1d1d; }

    /* Alerts */
    .alert { padding: 0.75rem 1rem; border-radius: 8px; margin-bottom: 1rem; display: flex; align-items: center; gap: 0.5rem; }
    .alert-success { background: rgba(34, 197, 94, 0.15); border: 1px solid rgba(34, 197, 94, 0.3); color: #86efac; }
    .alert-error { background: rgba(239, 68, 68, 0.15); border: 1px solid rgba(239, 68, 68, 0.3); color: #fca5a5; }

    /* File Table */
    .card { background: var(--surface); border: 1px solid var(--border); border-radius: 10px; overflow: hidden; }
    .table-wrap { overflow-x: auto; }
    table { width: 100%; border-collapse: collapse; text-align: left; }
    th, td { padding: 0.75rem 1rem; border-bottom: 1px solid var(--border); white-space: nowrap; }
    th { background: #162032; color: var(--text-muted); font-weight: 600; font-size: 12px; text-transform: uppercase; letter-spacing: 0.05em; }
    tr:last-child td { border-bottom: none; }
    tr:hover td { background: rgba(255,255,255,0.03); }
    .item-name { display: flex; align-items: center; gap: 0.5rem; font-weight: 500; }
    .icon-folder { color: #fbbf24; }
    .icon-file { color: #94a3b8; }
    .icon-img { color: #34d399; }
    .icon-zip { color: #a78bfa; }
    .row-actions { display: flex; gap: 0.25rem; }
    .row-btn { background: transparent; border: none; color: var(--text-muted); padding: 0.3rem; border-radius: 4px; cursor: pointer; display: inline-flex; }
    .row-btn:hover { background: var(--surface-hover); color: var(--text); }
    .row-btn.del:hover { background: rgba(239, 68, 68, 0.2); color: var(--danger); }

    /* Editor */
    .editor-box textarea { width: 100%; height: 65vh; background: #0b1120; color: #e2e8f0; border: none; padding: 1rem; font-family: "Fira Code", Consolas, monospace; font-size: 13px; line-height: 1.5; outline: none; resize: vertical; }
    .editor-header { padding: 0.75rem 1rem; background: #162032; border-bottom: 1px solid var(--border); display: flex; justify-content: space-between; align-items: center; }

    /* Modals */
    .modal-backdrop { position: fixed; inset: 0; background: rgba(0,0,0,0.7); display: none; align-items: center; justify-content: center; z-index: 1000; padding: 1rem; }
    .modal-backdrop.active { display: flex; }
    .modal { background: var(--surface); border: 1px solid var(--border); border-radius: 10px; width: 100%; max-width: 440px; padding: 1.5rem; box-shadow: 0 25px 50px -12px rgba(0,0,0,0.5); }
    .modal-lg { max-width: 800px; text-align: center; }
    .modal-header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 1rem; }
    .modal-header h3 { margin: 0; font-size: 1.1rem; }
    .modal input[type="text"], .modal input[type="file"] { width: 100%; padding: 0.65rem; border-radius: 6px; border: 1px solid var(--border); background: var(--bg); color: var(--text); margin-bottom: 1rem; }
    .modal-footer { display: flex; justify-content: flex-end; gap: 0.5rem; }
    #previewImg { max-width: 100%; max-height: 70vh; border-radius: 6px; }
</style>
</head>
<body>

<div class="topbar">
    <div class="brand">
        <span class="material-icons">folder_open</span>
        <span>PHP File Manager</span>
    </div>
    <div>
        <a href="?action=logout" class="btn btn-danger"><span class="material-icons">logout</span> Logout</a>
    </div>
</div>

<div class="sysinfo">
    <span><strong>OS:</strong> <?php echo htmlspecialchars($sys_uname); ?></span>
    <span><strong>PHP:</strong> <?php echo phpversion(); ?></span>
    <span><strong>Server:</strong> <?php echo htmlspecialchars(fm_get($_SERVER, 'SERVER_SOFTWARE', 'Unknown')); ?></span>
    <span><strong>Storage:</strong> <?php echo fm_format_bytes($disk_free); ?> free / <?php echo fm_format_bytes($disk_total); ?> (<?php echo $disk_pct; ?>% used)</span>
</div>

<div class="container">
    <?php if ($message): ?>
        <div class="alert alert-<?php echo $msg_type === 'error' ? 'error' : 'success'; ?>">
            <span class="material-icons"><?php echo $msg_type === 'error' ? 'error_outline' : 'check_circle'; ?></span>
            <?php echo htmlspecialchars($message); ?>
        </div>
    <?php endif; ?>

    <?php if ($edit_file !== ''): ?>
        <!-- FILE EDITOR VIEW -->
        <div class="card editor-box">
            <form method="post">
                <input type="hidden" name="action" value="save_file">
                <input type="hidden" name="item" value="<?php echo htmlspecialchars($edit_file); ?>">
                <div class="editor-header">
                    <div><span class="material-icons">edit</span> Editing: <strong><?php echo htmlspecialchars($edit_file); ?></strong></div>
                    <div style="display:flex; gap:0.5rem;">
                        <a href="<?php echo fm_url($rel_path); ?>" class="btn">Cancel</a>
                        <button type="submit" class="btn btn-primary"><span class="material-icons">save</span> Save Changes</button>
                    </div>
                </div>
                <textarea name="content" spellcheck="false"><?php echo htmlspecialchars($edit_content); ?></textarea>
            </form>
        </div>
    <?php else: ?>
        <!-- BREADCRUMB & TOOLBAR -->
        <div class="toolbar">
            <div class="breadcrumbs">
                <a href="<?php echo fm_url(''); ?>"><span class="material-icons">home</span> Root</a>
                <?php
                if ($rel_path !== '') {
                    $parts = explode(DIRECTORY_SEPARATOR, $rel_path);
                    $acc = '';
                    foreach ($parts as $part) {
                        if ($part === '') continue;
                        $acc = $acc ? $acc . '/' . $part : $part;
                        echo ' <span class="material-icons" style="color:var(--text-muted);font-size:16px;">chevron_right</span> ';
                        echo '<a href="' . fm_url($acc) . '">' . htmlspecialchars($part) . '</a>';
                    }
                }
                ?>
            </div>

            <div class="actions-bar">
                <button class="btn btn-primary" onclick="openModal('uploadModal')"><span class="material-icons">cloud_upload</span> Upload</button>
                <button class="btn" onclick="openModal('mkdirModal')"><span class="material-icons">create_new_folder</span> New Folder</button>
                <button class="btn" onclick="openModal('mkfileModal')"><span class="material-icons">note_add</span> New File</button>
            </div>
        </div>

        <!-- FILE LIST TABLE -->
        <div class="card">
            <div class="table-wrap">
                <table>
                    <thead>
                        <tr>
                            <th>Name</th>
                            <th>Size</th>
                            <th>Perms</th>
                            <th>Modified</th>
                            <th style="text-align:right;">Actions</th>
                        </tr>
                    </thead>
                    <tbody>
                        <?php if ($rel_path !== ''): 
                            $parent = dirname($rel_path);
                            if ($parent === '.') $parent = '';
                        ?>
                        <tr>
                            <td colspan="5">
                                <a href="<?php echo fm_url($parent); ?>" class="item-name">
                                    <span class="material-icons" style="color:var(--text-muted);">subdirectory_arrow_left</span> .. (Parent Directory)
                                </a>
                            </td>
                        </tr>
                        <?php endif; ?>

                        <?php if (empty($folders) && empty($files)): ?>
                        <tr>
                            <td colspan="5" style="text-align:center; padding:2rem; color:var(--text-muted);">This directory is empty.</td>
                        </tr>
                        <?php endif; ?>

                        <!-- FOLDERS -->
                        <?php foreach ($folders as $folder): 
                            $full = $current_dir . DIRECTORY_SEPARATOR . $folder;
                            $sub = $rel_path ? $rel_path . '/' . $folder : $folder;
                            $perms = fm_get_perms($full);
                        ?>
                        <tr>
                            <td>
                                <a href="<?php echo fm_url($sub); ?>" class="item-name">
                                    <span class="material-icons icon-folder">folder</span>
                                    <?php echo htmlspecialchars($folder); ?>
                                </a>
                            </td>
                            <td style="color:var(--text-muted);">Folder</td>
                            <td><code><?php echo $perms; ?></code></td>
                            <td style="color:var(--text-muted);"><?php echo date('Y-m-d H:i', @filemtime($full)); ?></td>
                            <td>
                                <div class="row-actions" style="justify-content:flex-end;">
                                    <button class="row-btn" title="Rename" onclick="openRename('<?php echo addslashes(htmlspecialchars($folder)); ?>')"><span class="material-icons">drive_file_rename_outline</span></button>
                                    <button class="row-btn" title="Chmod" onclick="openChmod('<?php echo addslashes(htmlspecialchars($folder)); ?>', '<?php echo $perms; ?>')"><span class="material-icons">admin_panel_settings</span></button>
                                    <a class="row-btn" title="Zip Folder" href="<?php echo fm_url($rel_path, 'zip=' . urlencode($folder)); ?>"><span class="material-icons">folder_zip</span></a>
                                    <a class="row-btn del" title="Delete" href="<?php echo fm_url($rel_path, 'del=' . urlencode($folder)); ?>" onclick="return confirm('Delete folder & all its contents?');"><span class="material-icons">delete</span></a>
                                </div>
                            </td>
                        </tr>
                        <?php endforeach; ?>

                        <!-- FILES -->
                        <?php foreach ($files as $file): 
                            $full = $current_dir . DIRECTORY_SEPARATOR . $file;
                            $ext = strtolower(pathinfo($file, PATHINFO_EXTENSION));
                            $is_img = in_array($ext, $image_exts);
                            $is_zip = ($ext === 'zip');
                            $perms = fm_get_perms($full);
                        ?>
                        <tr>
                            <td>
                                <div class="item-name">
                                    <?php if ($is_img): ?>
                                        <span class="material-icons icon-img">image</span>
                                        <a href="javascript:void(0)" onclick="openPreview('<?php echo fm_url($rel_path, 'raw=' . urlencode($file)); ?>', '<?php echo addslashes(htmlspecialchars($file)); ?>')"><?php echo htmlspecialchars($file); ?></a>
                                    <?php elseif ($is_zip): ?>
                                        <span class="material-icons icon-zip">archive</span>
                                        <span><?php echo htmlspecialchars($file); ?></span>
                                    <?php else: ?>
                                        <span class="material-icons icon-file">description</span>
                                        <a href="<?php echo fm_url($rel_path, 'edit=' . urlencode($file)); ?>"><?php echo htmlspecialchars($file); ?></a>
                                    <?php endif; ?>
                                </div>
                            </td>
                            <td><?php echo fm_format_bytes(@filesize($full)); ?></td>
                            <td><code><?php echo $perms; ?></code></td>
                            <td style="color:var(--text-muted);"><?php echo date('Y-m-d H:i', @filemtime($full)); ?></td>
                            <td>
                                <div class="row-actions" style="justify-content:flex-end;">
                                    <?php if ($is_img): ?>
                                        <button class="row-btn" title="Preview" onclick="openPreview('<?php echo fm_url($rel_path, 'raw=' . urlencode($file)); ?>', '<?php echo addslashes(htmlspecialchars($file)); ?>')"><span class="material-icons">visibility</span></button>
                                    <?php else: ?>
                                        <a class="row-btn" title="Edit" href="<?php echo fm_url($rel_path, 'edit=' . urlencode($file)); ?>"><span class="material-icons">edit</span></a>
                                    <?php endif; ?>
                                    <a class="row-btn" title="Download" href="<?php echo fm_url($rel_path, 'dl=' . urlencode($file)); ?>"><span class="material-icons">download</span></a>
                                    <button class="row-btn" title="Rename" onclick="openRename('<?php echo addslashes(htmlspecialchars($file)); ?>')"><span class="material-icons">drive_file_rename_outline</span></button>
                                    <button class="row-btn" title="Chmod" onclick="openChmod('<?php echo addslashes(htmlspecialchars($file)); ?>', '<?php echo $perms; ?>')"><span class="material-icons">admin_panel_settings</span></button>
                                    <?php if ($is_zip): ?>
                                        <a class="row-btn" title="Unzip Here" href="<?php echo fm_url($rel_path, 'unzip=' . urlencode($file)); ?>"><span class="material-icons">unarchive</span></a>
                                    <?php else: ?>
                                        <a class="row-btn" title="Zip File" href="<?php echo fm_url($rel_path, 'zip=' . urlencode($file)); ?>"><span class="material-icons">folder_zip</span></a>
                                    <?php endif; ?>
                                    <a class="row-btn del" title="Delete" href="<?php echo fm_url($rel_path, 'del=' . urlencode($file)); ?>" onclick="return confirm('Delete <?php echo addslashes(htmlspecialchars($file)); ?>?');"><span class="material-icons">delete</span></a>
                                </div>
                            </td>
                        </tr>
                        <?php endforeach; ?>
                    </tbody>
                </table>
            </div>
        </div>
    <?php endif; ?>
</div>

<!-- MODALS -->
<div class="modal-backdrop" id="uploadModal">
    <div class="modal">
        <div class="modal-header"><h3>Upload Files</h3><button class="row-btn" onclick="closeModals()"><span class="material-icons">close</span></button></div>
        <form method="post" enctype="multipart/form-data">
            <input type="hidden" name="action" value="upload">
            <input type="file" name="files[]" multiple required>
            <div class="modal-footer">
                <button type="button" class="btn" onclick="closeModals()">Cancel</button>
                <button type="submit" class="btn btn-primary">Upload</button>
            </div>
        </form>
    </div>
</div>

<div class="modal-backdrop" id="mkdirModal">
    <div class="modal">
        <div class="modal-header"><h3>New Folder</h3><button class="row-btn" onclick="closeModals()"><span class="material-icons">close</span></button></div>
        <form method="post">
            <input type="hidden" name="action" value="mkdir">
            <input type="text" name="name" placeholder="Folder name" required>
            <div class="modal-footer">
                <button type="button" class="btn" onclick="closeModals()">Cancel</button>
                <button type="submit" class="btn btn-primary">Create</button>
            </div>
        </form>
    </div>
</div>

<div class="modal-backdrop" id="mkfileModal">
    <div class="modal">
        <div class="modal-header"><h3>New File</h3><button class="row-btn" onclick="closeModals()"><span class="material-icons">close</span></button></div>
        <form method="post">
            <input type="hidden" name="action" value="mkfile">
            <input type="text" name="name" placeholder="index.html" required>
            <div class="modal-footer">
                <button type="button" class="btn" onclick="closeModals()">Cancel</button>
                <button type="submit" class="btn btn-primary">Create</button>
            </div>
        </form>
    </div>
</div>

<div class="modal-backdrop" id="renameModal">
    <div class="modal">
        <div class="modal-header"><h3>Rename Item</h3><button class="row-btn" onclick="closeModals()"><span class="material-icons">close</span></button></div>
        <form method="post">
            <input type="hidden" name="action" value="rename">
            <input type="hidden" name="old_name" id="renameOld">
            <input type="text" name="new_name" id="renameNew" required>
            <div class="modal-footer">
                <button type="button" class="btn" onclick="closeModals()">Cancel</button>
                <button type="submit" class="btn btn-primary">Rename</button>
            </div>
        </form>
    </div>
</div>

<div class="modal-backdrop" id="chmodModal">
    <div class="modal">
        <div class="modal-header"><h3>Change Permissions (Chmod)</h3><button class="row-btn" onclick="closeModals()"><span class="material-icons">close</span></button></div>
        <form method="post">
            <input type="hidden" name="action" value="chmod">
            <input type="hidden" name="item" id="chmodItem">
            <p style="margin:0 0 0.5rem; color:var(--text-muted); font-size:13px;">Enter octal mode (e.g., <code>0755</code> or <code>0644</code>):</p>
            <input type="text" name="mode" id="chmodMode" required>
            <div class="modal-footer">
                <button type="button" class="btn" onclick="closeModals()">Cancel</button>
                <button type="submit" class="btn btn-primary">Apply</button>
            </div>
        </form>
    </div>
</div>

<div class="modal-backdrop" id="previewModal" onclick="if(event.target===this) closeModals()">
    <div class="modal modal-lg">
        <div class="modal-header"><h3 id="previewTitle">Preview</h3><button class="row-btn" onclick="closeModals()"><span class="material-icons">close</span></button></div>
        <img id="previewImg" src="" alt="Preview">
    </div>
</div>

<script>
function openModal(id) {
    closeModals();
    document.getElementById(id).className = 'modal-backdrop active';
}
function closeModals() {
    var modals = document.querySelectorAll('.modal-backdrop');
    for (var i = 0; i < modals.length; i++) {
        modals[i].className = 'modal-backdrop';
    }
}
function openRename(name) {
    document.getElementById('renameOld').value = name;
    document.getElementById('renameNew').value = name;
    openModal('renameModal');
}
function openChmod(name, mode) {
    document.getElementById('chmodItem').value = name;
    document.getElementById('chmodMode').value = mode;
    openModal('chmodModal');
}
function openPreview(url, name) {
    document.getElementById('previewTitle').innerText = name;
    document.getElementById('previewImg').src = url;
    openModal('previewModal');
}
</script>
</body>
</html>
