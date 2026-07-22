using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace WindowsDuckyOptimizer
{
    // Un "feature" = une case a cocher qui correspond a un switch du script
    // Optimize-Gaming.ps1 (meme nom cote PowerShell, cf. param() du script).
    internal sealed class Feature
    {
        public string SwitchName;
        public string Title;
        public string Description;
        public bool DefaultChecked;
        public bool IsWarning; // rendu en orange, reserve au tweak VBS

        public CheckBox CheckBox; // rempli au moment de la construction de l'UI
    }

    internal sealed class MainForm : Form
    {
        private static readonly Color BgColor = Color.FromArgb(18, 18, 21);
        private static readonly Color PanelColor = Color.FromArgb(27, 27, 32);
        private static readonly Color TextColor = Color.FromArgb(230, 230, 235);
        private static readonly Color SubTextColor = Color.FromArgb(150, 150, 158);
        private static readonly Color AccentGreen = Color.FromArgb(64, 200, 122);
        private static readonly Color AccentRed = Color.FromArgb(224, 82, 82);
        private static readonly Color WarnColor = Color.FromArgb(230, 160, 60);

        private readonly List<Feature> _features = new List<Feature>
        {
            new Feature {
                SwitchName = "PowerPlan", Title = "Plan d'alimentation Ultimate Performance",
                Description = "Elimine le throttling CPU du plan Equilibre. Desactive aussi la mise en veille USB (impact batterie sur portable).",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "MMCSS", Title = "Priorite CPU/GPU aux jeux (MMCSS)",
                Description = "Empeche Windows de brider les jeux au profit des taches en arriere-plan.",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "HAGS", Title = "GPU Hardware Scheduling (HAGS)",
                Description = "Delegue la gestion de la file d'attente GPU au GPU. Redemarrage requis pour prise en compte.",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "GameDVR", Title = "Desactiver Xbox Game Bar / Game DVR",
                Description = "Coupe l'enregistrement en arriere-plan qui consomme CPU/GPU en continu.",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "VisualEffects", Title = "Effets visuels -> Performance",
                Description = "Desactive animations et transparences du bureau (aucun impact en plein ecran).",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "GameMode", Title = "Activer Windows Game Mode",
                Description = "Fonctionnalite officielle Microsoft : priorite au jeu au premier plan, bloque les redemarrages Windows Update pendant une partie.",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "MouseAcceleration", Title = "Desactiver l'acceleration de la souris",
                Description = "Ratio 1:1 constant entre mouvement physique et deplacement du curseur. Utile en FPS competitif.",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "NetworkTweaks", Title = "Optimisations reseau (Nagle / throttling)",
                Description = "Reduit la latence reseau (ping). Aucun impact sur les FPS.",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "TempCleanup", Title = "Nettoyer les fichiers temporaires",
                Description = "Libere de l'espace disque (cache DirectX/shaders, temp Windows). Aucun risque.",
                DefaultChecked = true
            },
            new Feature {
                SwitchName = "DisableVBS", Title = "Desactiver Memory Integrity (VBS) / Virtual Machine Platform",
                Description = "Gain possible de 4 a 15% de FPS. ATTENTION : reduit la protection contre les exploits noyau et le vol d'identifiants, et casse WSL2/Docker/Hyper-V/emulateurs Android tant que non reactive. Decoche par defaut.",
                DefaultChecked = false,
                IsWarning = true
            },
        };

        // Nombre de marqueurs "--- ... ---" que chaque script emet a coup sur
        // (une ligne par section, qu'elle soit executee ou ignorée) : ca sert
        // a caler une barre de progression determinee sur la sortie du script.
        private const int OptimizeStepCount = 11;
        private const int RestoreStepCount = 9;
        private static readonly Regex StepMarker = new Regex(@"---\s*(.+?)\s*---");

        private readonly ProgressBar _progressBar;
        private readonly Label _stepLabel;
        private readonly LinkLabel _logLink;
        private readonly Button _applyButton;
        private readonly Button _rollbackButton;
        private readonly Label _statusLabel;

        private int _stepsDone;
        private string _lastLogPath;
        private readonly Icon _appIcon;

        // Charge icon.ico / logo.png depuis les ressources embarquees dans l'exe
        // (voir <EmbeddedResource> dans le .csproj) : ca marche aussi bien en
        // debug qu'une fois publie en fichier unique self-contained.
        private static Icon LoadEmbeddedIcon(string logicalName)
        {
            try
            {
                using (var stream = typeof(MainForm).Assembly.GetManifestResourceStream(logicalName))
                {
                    return stream != null ? new Icon(stream) : null;
                }
            }
            catch { return null; }
        }

        private static Image LoadEmbeddedImage(string logicalName)
        {
            try
            {
                using (var stream = typeof(MainForm).Assembly.GetManifestResourceStream(logicalName))
                {
                    return stream != null ? Image.FromStream(stream) : null;
                }
            }
            catch { return null; }
        }

        public MainForm()
        {
            _appIcon = LoadEmbeddedIcon("icon.ico");
            if (_appIcon != null) Icon = _appIcon;

            Text = "Windows Ducky Optimizer";
            BackColor = BgColor;
            Font = new Font("Segoe UI", 9.5f);
            ClientSize = new Size(860, 720);
            MinimumSize = new Size(760, 600);
            StartPosition = FormStartPosition.CenterScreen;

            var header = new Panel { Dock = DockStyle.Top, Height = 78, BackColor = PanelColor };

            var logoImage = LoadEmbeddedImage("logo.png");
            var titleLeft = 20;
            if (logoImage != null)
            {
                var logoBox = new PictureBox
                {
                    Image = logoImage,
                    SizeMode = PictureBoxSizeMode.Zoom,
                    Size = new Size(56, 56),
                    Location = new Point(16, 11)
                };
                header.Controls.Add(logoBox);
                titleLeft = 84;
            }

            var title = new Label
            {
                Text = "Windows Ducky Optimizer",
                Font = new Font("Segoe UI Semibold", 20f, FontStyle.Bold),
                ForeColor = AccentGreen,
                AutoSize = true,
                Location = new Point(titleLeft, 10)
            };
            var subtitle = new Label
            {
                Text = "Optimisation gaming pour Windows - coche ce que tu veux appliquer",
                Font = new Font("Segoe UI", 9.5f),
                ForeColor = SubTextColor,
                AutoSize = true,
                Location = new Point(titleLeft + 2, 46)
            };
            header.Controls.Add(title);
            header.Controls.Add(subtitle);

            var listPanel = new Panel
            {
                Dock = DockStyle.Fill,
                BackColor = BgColor,
                AutoScroll = true,
                Padding = new Padding(20, 10, 20, 10)
            };

            int y = 4;
            foreach (var feature in _features)
            {
                var card = BuildFeatureCard(feature, ref y);
                listPanel.Controls.Add(card);
            }

            _progressBar = new ProgressBar
            {
                Style = ProgressBarStyle.Continuous,
                Minimum = 0,
                Maximum = 100,
                Value = 0,
                Height = 20,
                Location = new Point(20, 14),
                Width = 700
            };
            _stepLabel = new Label
            {
                Text = "En attente.",
                ForeColor = SubTextColor,
                Font = new Font("Segoe UI", 8.5f),
                AutoSize = true,
                Location = new Point(20, 38)
            };
            _logLink = new LinkLabel
            {
                Text = "",
                LinkColor = AccentGreen,
                ActiveLinkColor = AccentGreen,
                VisitedLinkColor = AccentGreen,
                Font = new Font("Segoe UI", 8.5f, FontStyle.Underline),
                AutoSize = true,
                Location = new Point(400, 38),
                Visible = false
            };
            _logLink.LinkClicked += (s, e) =>
            {
                if (!string.IsNullOrEmpty(_lastLogPath) && File.Exists(_lastLogPath))
                    Process.Start("notepad.exe", "\"" + _lastLogPath + "\"");
            };

            var progressPanel = new Panel { Dock = DockStyle.Bottom, Height = 66, BackColor = PanelColor };
            progressPanel.Controls.Add(_progressBar);
            progressPanel.Controls.Add(_stepLabel);
            progressPanel.Controls.Add(_logLink);

            _statusLabel = new Label
            {
                Text = "Pret. Execute en tant qu'administrateur.",
                ForeColor = SubTextColor,
                AutoSize = true,
                Location = new Point(20, 14)
            };

            _applyButton = MakeButton("Appliquer la selection", AccentGreen, Color.Black);
            _applyButton.Location = new Point(560, 8);
            _applyButton.Click += async (s, e) => await RunApply();

            _rollbackButton = MakeButton("Tout restaurer", AccentRed, Color.White);
            _rollbackButton.Location = new Point(720, 8);
            _rollbackButton.Width = 130;
            _rollbackButton.Click += async (s, e) => await RunRollback();

            var buttonPanel = new Panel { Dock = DockStyle.Bottom, Height = 56, BackColor = PanelColor };
            buttonPanel.Controls.Add(_statusLabel);
            buttonPanel.Controls.Add(_applyButton);
            buttonPanel.Controls.Add(_rollbackButton);

            Controls.Add(listPanel);
            Controls.Add(progressPanel);
            Controls.Add(buttonPanel);
            Controls.Add(header);
        }

        private Panel BuildFeatureCard(Feature feature, ref int y)
        {
            var card = new Panel
            {
                Width = 780,
                Height = feature.IsWarning ? 78 : 60,
                Top = y,
                Left = 0,
                BackColor = PanelColor,
                Margin = new Padding(0, 0, 0, 8)
            };
            y += card.Height + 10;

            var cb = new CheckBox
            {
                Checked = feature.DefaultChecked,
                AutoSize = false,
                Location = new Point(14, 12),
                Size = new Size(24, 24),
                ForeColor = TextColor,
                BackColor = PanelColor
            };
            feature.CheckBox = cb;

            var titleLabel = new Label
            {
                Text = feature.Title,
                ForeColor = feature.IsWarning ? WarnColor : TextColor,
                Font = new Font("Segoe UI Semibold", 10f, FontStyle.Bold),
                AutoSize = true,
                Location = new Point(46, 8)
            };
            var descLabel = new Label
            {
                Text = feature.Description,
                ForeColor = SubTextColor,
                Font = new Font("Segoe UI", 8.5f),
                AutoSize = false,
                Size = new Size(710, feature.IsWarning ? 48 : 30),
                Location = new Point(46, 28)
            };

            card.Controls.Add(cb);
            card.Controls.Add(titleLabel);
            card.Controls.Add(descLabel);

            // Rendre toute la carte cliquable, pas juste la case
            EventHandler toggle = (s, e) => { cb.Checked = !cb.Checked; };
            titleLabel.Click += toggle;
            descLabel.Click += toggle;
            card.Click += toggle;

            return card;
        }

        private RoundedButton MakeButton(string text, Color back, Color fore)
        {
            var b = new RoundedButton
            {
                Text = text,
                BackColor = back,
                ForeColor = fore,
                HoverColor = Shade(back, 22),
                PressedColor = Shade(back, -22),
                CornerRadius = 8,
                Height = 38,
                Width = 150,
                Font = new Font("Segoe UI Semibold", 9.5f, FontStyle.Bold)
            };

            // FlatStyle.Flat n'assombrit pas automatiquement un bouton desactive :
            // on simule l'etat "grise" nous-memes quand SetBusy() le desactive.
            b.EnabledChanged += (s, e) =>
            {
                b.BackColor = b.Enabled ? back : Shade(PanelColor, 18);
                b.ForeColor = b.Enabled ? fore : SubTextColor;
                b.Cursor = b.Enabled ? Cursors.Hand : Cursors.Default;
            };

            return b;
        }

        private static Color Shade(Color color, int amount)
        {
            int r = Math.Max(0, Math.Min(255, color.R + amount));
            int g = Math.Max(0, Math.Min(255, color.G + amount));
            int b = Math.Max(0, Math.Min(255, color.B + amount));
            return Color.FromArgb(color.A, r, g, b);
        }

        // Appelee pour chaque ligne de sortie du script. Si la ligne correspond
        // a un marqueur "--- Section ---", on avance la barre de progression
        // et on affiche le nom de la section en cours.
        private void OnScriptLine(string line, int totalSteps)
        {
            if (InvokeRequired) { Invoke(new Action(() => OnScriptLine(line, totalSteps))); return; }

            var match = StepMarker.Match(line);
            if (!match.Success) return;

            _stepsDone = Math.Min(_stepsDone + 1, totalSteps);
            _progressBar.Value = Math.Min(100, (int)Math.Round(100.0 * _stepsDone / totalSteps));
            _stepLabel.Text = string.Format("({0}/{1}) {2}", _stepsDone, totalSteps, match.Groups[1].Value);
        }

        private void ResetProgress(string logPath)
        {
            if (InvokeRequired) { Invoke(new Action(() => ResetProgress(logPath))); return; }
            _stepsDone = 0;
            _progressBar.Value = 0;
            _stepLabel.Text = "Demarrage...";
            _lastLogPath = logPath;
            _logLink.Visible = false;
        }

        private void SetBusy(bool busy, string status)
        {
            if (InvokeRequired) { Invoke(new Action(() => SetBusy(busy, status))); return; }
            _applyButton.Enabled = !busy;
            _rollbackButton.Enabled = !busy;
            foreach (var f in _features) f.CheckBox.Enabled = !busy;
            _statusLabel.Text = status;
            if (!busy)
            {
                _progressBar.Value = 100;
                _logLink.Text = "Voir le journal detaille (" + Path.GetFileName(_lastLogPath ?? "") + ")";
                _logLink.Visible = _lastLogPath != null;
            }
        }

        // Resout le chemin d'un script : d'abord a cote de l'exe / dans le repo
        // (usage en dev, checkout local), sinon on extrait la copie embarquee
        // dans l'exe (cas standalone : exe seul telecharge depuis une Release).
        private static string ResolveScript(string fileName)
        {
            var exeDir = AppDomain.CurrentDomain.BaseDirectory;

            var direct = Path.Combine(exeDir, fileName);
            if (File.Exists(direct)) return direct;

            var parent = Directory.GetParent(exeDir.TrimEnd('\\'));
            if (parent != null)
            {
                var parentPath = Path.Combine(parent.FullName, fileName);
                if (File.Exists(parentPath)) return parentPath;
            }

            return ExtractEmbeddedScript(fileName);
        }

        private static string ExtractEmbeddedScript(string logicalName)
        {
            // %LOCALAPPDATA%, pas %TEMP% : Optimize-Gaming.ps1 propose de nettoyer
            // "$env:TEMP\*" (case a cocher activee par defaut), ce qui supprimerait
            // le script extrait et son propre journal juste apres les avoir ecrits.
            var extractDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "WindowsDuckyOptimizer");
            Directory.CreateDirectory(extractDir);
            var destPath = Path.Combine(extractDir, logicalName);

            using (var stream = typeof(MainForm).Assembly.GetManifestResourceStream(logicalName))
            {
                if (stream == null)
                    throw new FileNotFoundException("Script embarque introuvable : " + logicalName);

                // Toujours reecrit pour rester en phase avec la version embarquee
                // dans l'exe actuellement execute (evite un script perime en cache).
                using (var fileStream = new FileStream(destPath, FileMode.Create, FileAccess.Write))
                {
                    stream.CopyTo(fileStream);
                }
            }

            return destPath;
        }

        private async Task RunApply()
        {
            string scriptPath;
            try
            {
                scriptPath = ResolveScript("Optimize-Gaming.ps1");
            }
            catch (Exception ex)
            {
                ShowError("Introuvable : Optimize-Gaming.ps1", ex);
                return;
            }

            var vbsFeature = _features.Find(f => f.SwitchName == "DisableVBS");
            if (vbsFeature != null && vbsFeature.CheckBox.Checked)
            {
                var confirm = MessageBox.Show(this,
                    "Tu as coche la desactivation de Memory Integrity (VBS) / Virtual Machine Platform.\n\n" +
                    "Ca reduit la protection contre les exploits noyau et casse WSL2/Docker/Hyper-V/emulateurs Android " +
                    "tant que ce n'est pas reactive.\n\nConfirmer quand meme ?",
                    "Compromis securite", MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
                if (confirm != DialogResult.Yes) return;
            }

            var args = new StringBuilder();
            args.Append("-NoProfile -ExecutionPolicy Bypass -File \"").Append(scriptPath).Append("\" ");
            foreach (var f in _features)
            {
                args.Append("-").Append(f.SwitchName).Append(" ").Append(f.CheckBox.Checked ? "true" : "false").Append(" ");
            }

            // Le script ecrit son journal dans son propre dossier ($PSScriptRoot), qui est
            // le dossier temp d'extraction en usage standalone : il faut suivre scriptPath,
            // pas _scriptDir (dossier de l'exe), sous peine de pointer vers un fichier absent.
            var logPath = Path.Combine(Path.GetDirectoryName(scriptPath), "optimize-log.txt");
            ResetProgress(logPath);
            SetBusy(true, "Application en cours...");

            try
            {
                var result = await RunPowerShell(args.ToString(), OptimizeStepCount);
                SetBusy(false, result.ExitCode == 0
                    ? "Termine. Redemarrage recommande pour HAGS/plan d'alimentation."
                    : "Termine avec des erreurs (code " + result.ExitCode + "). Voir le journal.");

                if (result.ExitCode == 0)
                {
                    PromptRestart("Un redemarrage est necessaire pour appliquer certains reglages (HAGS, plan d'alimentation).");
                }
                else
                {
                    ShowScriptError(result, logPath);
                }
            }
            catch (Exception ex)
            {
                SetBusy(false, "Erreur inattendue pendant l'application. Voir le detail.");
                ShowError("Echec de l'application des reglages", ex);
            }
        }

        private async Task RunRollback()
        {
            string scriptPath;
            try
            {
                scriptPath = ResolveScript("Restore-Gaming.ps1");
            }
            catch (Exception ex)
            {
                ShowError("Introuvable : Restore-Gaming.ps1", ex);
                return;
            }

            var confirm = MessageBox.Show(this,
                "Ca remet TOUS les reglages a leur valeur par defaut Windows, independamment des cases cochees ci-dessus.\n\nConfirmer le rollback ?",
                "Rollback complet", MessageBoxButtons.YesNo, MessageBoxIcon.Question);
            if (confirm != DialogResult.Yes) return;

            var args = "-NoProfile -ExecutionPolicy Bypass -File \"" + scriptPath + "\"";

            var logPath = Path.Combine(Path.GetDirectoryName(scriptPath), "restore-log.txt");
            ResetProgress(logPath);
            SetBusy(true, "Rollback en cours...");

            try
            {
                var result = await RunPowerShell(args, RestoreStepCount);
                SetBusy(false, result.ExitCode == 0
                    ? "Rollback termine. Redemarrage recommande."
                    : "Rollback termine avec des erreurs (code " + result.ExitCode + "). Voir le journal.");

                if (result.ExitCode == 0)
                {
                    PromptRestart("Un redemarrage est necessaire pour finaliser la restauration des reglages.");
                }
                else
                {
                    ShowScriptError(result, logPath);
                }
            }
            catch (Exception ex)
            {
                SetBusy(false, "Erreur inattendue pendant le rollback. Voir le detail.");
                ShowError("Echec du rollback", ex);
            }
        }

        // Affiche une exception C# inattendue (powershell.exe introuvable, acces refuse
        // en ecriture dans %TEMP%, etc.) au lieu de planter l'appli silencieusement.
        private void ShowError(string context, Exception ex)
        {
            MessageBox.Show(this, context + "\n\n" + ex, "Windows Ducky Optimizer", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }

        // Le script s'est termine en erreur : sa sortie d'erreur (jusqu'ici ignoree en
        // silence par RunPowerShell) est remontee a l'utilisateur et ajoutee au journal.
        private void ShowScriptError(ScriptResult result, string logPath)
        {
            var detail = string.IsNullOrWhiteSpace(result.StdErr)
                ? "Aucun detail renvoye par PowerShell (code " + result.ExitCode + ")."
                : result.StdErr.Trim();

            try
            {
                File.AppendAllText(logPath, Environment.NewLine +
                    "--- Erreur PowerShell (code " + result.ExitCode + ") ---" + Environment.NewLine +
                    detail + Environment.NewLine);
            }
            catch { }

            MessageBox.Show(this, detail, "Erreur du script PowerShell (code " + result.ExitCode + ")",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        }

        // Fenetre dediee (plutot qu'un MessageBox standard) pour proposer soit un
        // redemarrage immediat via shutdown.exe, soit de reporter a plus tard.
        private void PromptRestart(string message)
        {
            using (var dlg = new Form
            {
                Text = "Redemarrage necessaire",
                BackColor = PanelColor,
                ForeColor = TextColor,
                FormBorderStyle = FormBorderStyle.FixedDialog,
                StartPosition = FormStartPosition.CenterParent,
                MinimizeBox = false,
                MaximizeBox = false,
                ShowIcon = _appIcon != null,
                Icon = _appIcon,
                ClientSize = new Size(420, 160),
                Font = new Font("Segoe UI", 9.5f)
            })
            {
                var label = new Label
                {
                    Text = message,
                    ForeColor = TextColor,
                    AutoSize = false,
                    Size = new Size(380, 70),
                    Location = new Point(20, 20)
                };

                var restartNowButton = MakeButton("Redemarrer maintenant", AccentGreen, Color.Black);
                restartNowButton.Location = new Point(20, 106);
                restartNowButton.Width = 190;
                restartNowButton.Click += (s, e) =>
                {
                    try { Process.Start("shutdown.exe", "/r /t 5"); } catch { }
                    dlg.Close();
                };

                var laterButton = MakeButton("Plus tard", Color.FromArgb(45, 45, 52), TextColor);
                laterButton.Location = new Point(220, 106);
                laterButton.Width = 130;
                laterButton.Click += (s, e) => dlg.Close();

                dlg.Controls.Add(label);
                dlg.Controls.Add(restartNowButton);
                dlg.Controls.Add(laterButton);
                dlg.ShowDialog(this);
            }
        }

        private sealed class ScriptResult
        {
            public int ExitCode;
            public string StdErr;
        }

        private Task<ScriptResult> RunPowerShell(string arguments, int totalSteps)
        {
            return Task.Run(() =>
            {
                var psi = new ProcessStartInfo
                {
                    FileName = "powershell.exe",
                    Arguments = arguments,
                    UseShellExecute = false,
                    RedirectStandardOutput = true,
                    RedirectStandardError = true,
                    CreateNoWindow = true,
                    StandardOutputEncoding = Encoding.UTF8,
                    StandardErrorEncoding = Encoding.UTF8
                };

                var stdErr = new StringBuilder();
                using (var proc = new Process { StartInfo = psi, EnableRaisingEvents = true })
                {
                    proc.OutputDataReceived += (s, e) => { if (e.Data != null) OnScriptLine(e.Data, totalSteps); };
                    proc.ErrorDataReceived += (s, e) => { if (e.Data != null) stdErr.AppendLine(e.Data); };
                    proc.Start();
                    proc.BeginOutputReadLine();
                    proc.BeginErrorReadLine();
                    proc.WaitForExit();
                    return new ScriptResult { ExitCode = proc.ExitCode, StdErr = stdErr.ToString() };
                }
            });
        }

        [STAThread]
        public static void Main()
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            // Filet de securite : sans ca, une exception non geree (thread UI ou pool de
            // threads) plante l'appli sans aucun message exploitable pour l'utilisateur.
            Application.ThreadException += (s, e) =>
                MessageBox.Show("Erreur inattendue :\n\n" + e.Exception, "Windows Ducky Optimizer", MessageBoxButtons.OK, MessageBoxIcon.Error);
            AppDomain.CurrentDomain.UnhandledException += (s, e) =>
                MessageBox.Show("Erreur inattendue :\n\n" + e.ExceptionObject, "Windows Ducky Optimizer", MessageBoxButtons.OK, MessageBoxIcon.Error);

            Application.Run(new MainForm());
        }
    }
}
