"""Local LifeOS experiment logging. Nothing is uploaded; works while LifeOS is closed.

In a notebook under ai/trainings/<dataset>, after model.fit():
    from lifeos_tracker import log_run
    log_run("Human Activity", model=model, history=history,
            kind="Classification", batch_size=32, seed=42,
            change="Added a hidden layer", preprocessing="StandardScaler",
            features="Removed constant columns",
            test_metrics={"accuracy": 0.91, "f1": 0.90},  # use YOUR measured results
            notes="Try a smaller layer next.")

Pass test_metrics only when you have actually evaluated an untouched test set.
History's final epoch is recorded by default; explicit train_metrics or
validation_metrics can override it if you evaluate restored best weights.
"""
from datetime import datetime, timezone
from pathlib import Path
import json
import math
import re
import os
import uuid

_INBOX = (Path(os.environ.get("APPDATA", str(Path.home() / "AppData" / "Roaming"))) if os.name == "nt" else Path.home() / "Library" / "Application Support") / "LifeOS" / "TrainingInbox"
_ALIASES = {"acc": "accuracy", "binary_accuracy": "accuracy", "categorical_accuracy": "accuracy",
            "sparse_categorical_accuracy": "accuracy", "f1_score": "f1", "mean_absolute_error": "mae",
            "mean_squared_error": "mse", "root_mean_squared_error": "rmse",
            "mean_absolute_percentage_error": "mape", "r2_score": "r2"}

def _number(value):
    try:
        x = float(value)
        return x if math.isfinite(x) else None
    except (ValueError, TypeError, OverflowError):
        return None

def _key(name):
    name = str(name).strip().lower().replace(" ", "_").replace("-", "_")
    if name.startswith("val_"):
        return "val_" + _ALIASES.get(name[4:], name[4:])
    return _ALIASES.get(name, name)

def _metrics(values):
    if not values:
        return {}
    if not hasattr(values, "items"):
        raise TypeError("Metrics must be a dictionary, e.g. model.evaluate(..., return_dict=True)")
    result = {}
    for k, v in values.items():
        x = _number(v)
        if x is not None:
            result[_key(k)] = x
    return result

def _describe_model(model):
    if model is None:
        return ""
    lines = []
    for layer in getattr(model, "layers", []):
        try:
            cfg = layer.get_config()
        except Exception:
            cfg = {}
        fields = [f"{k}={cfg[k]}" for k in ("units", "filters", "kernel_size", "strides", "activation", "rate", "pool_size") if k in cfg]
        lines.append(type(layer).__name__ + (" (" + ", ".join(fields) + ")" if fields else ""))
    try:
        lines.append(f"Parameters: {model.count_params():,}")
    except Exception:
        pass
    return "\n".join(lines)[:12000]

def log_run(dataset, model=None, history=None, *, kind="Classification", name=None,
            change="", preprocessing="", preprocessing_attempts="", features="", batch_size=None, seed=None,
            optimizer=None, learning_rate=None, loss=None, epochs=None,
            train_metrics=None, validation_metrics=None, test_metrics=None,
            architecture=None, notes="", path="", run_id=None, diagnostics=None, _inbox=None):
    """Queue a real completed experiment and return its UUID; no training performed."""
    dataset = str(dataset).strip()
    if not dataset:
        raise ValueError("Dataset name is required")
    kind = str(kind).title()
    if kind not in {"Classification", "Regression", "Other"}:
        raise ValueError("kind must be Classification, Regression, or Other")
    rid = str(uuid.UUID(str(run_id))) if run_id else str(uuid.uuid4())
    raw_history = getattr(history, "history", history) or {}
    if not hasattr(raw_history, "items"):
        raise TypeError("history must be a Keras History object or dictionary")
    curves = {}
    for key, values in raw_history.items():
        curves[_key(key)] = [_number(v) for v in values][:3000]
    train, validation = {}, {}
    for key, values in curves.items():
        if values and values[-1] is not None:
            (validation if key.startswith("val_") else train)[key[4:] if key.startswith("val_") else key] = values[-1]
    train.update(_metrics(train_metrics))
    validation.update(_metrics(validation_metrics))
    opt = getattr(model, "optimizer", None)
    if optimizer is None and opt is not None:
        optimizer = type(opt).__name__
    if learning_rate is None and opt is not None:
        learning_rate = _number(getattr(opt, "learning_rate", None))
    if loss is None and model is not None:
        model_loss = getattr(model, "loss", None)
        loss = model_loss if isinstance(model_loss, str) else getattr(model_loss, "name", None)
    if epochs is None and curves:
        epochs = max(map(len, curves.values()))
    values = {"optimizer": optimizer, "learning_rate": learning_rate, "loss": loss, "epochs": epochs,
              "batch_size": batch_size, "seed": seed, "preprocessing": preprocessing, "preprocessing_attempts": preprocessing_attempts, "features": features}
    config = {}
    for k,v in values.items():
        if v is None or v == "":
            continue
        if k in {"learning_rate", "epochs", "batch_size", "seed"}:
            x = _number(v)
            if x is not None:
                config[k] = int(x) if k != "learning_rate" else x
        else:
            config[k] = str(v)[:3000]
    payload = {"id": rid, "dataset": dataset[:120], "kind": kind, "path": str(path)[:1000],
               "run": {"name": str(name or f"Run {datetime.now().strftime('%d %b %H:%M:%S')}")[:150],
                       "created": datetime.now(timezone.utc).isoformat(), "change": str(change)[:1000],
                       "architecture": str(architecture if architecture is not None else _describe_model(model))[:12000],
                       "notes": str(notes)[:8000], "config": config, "metrics": {"train": train, "validation": validation,
                       "test": _metrics(test_metrics)}, "history": curves, "diagnostics": diagnostics or {}}}
    data = json.dumps(payload, ensure_ascii=False, allow_nan=False).encode("utf-8")
    if len(data) > 1_000_000:
        raise ValueError("Experiment summary too large; shorten history or notes.")
    inbox = Path(_inbox) if _inbox else _INBOX
    inbox.mkdir(parents=True, exist_ok=True, mode=0o700)
    dest = inbox / (rid + ".json")
    tmp = inbox / ("." + rid + "." + uuid.uuid4().hex + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
        # Atomic publication to the inbox, with no partial JSON visible to LifeOS.
        os.replace(tmp, dest)
    finally:
        if tmp.exists():
            tmp.unlink()
    return rid
import ast as _ast
import time as _time
from weakref import WeakKeyDictionary as _WeakKeyDictionary

# Fit durations are recorded only when the button was created before the fit.
# This is elapsed cell time, not an estimate of isolated model.fit time.
_TRACKED_CELLS = {}
_TRACKING_SHELLS = set()

def _cell_tree(source):
    try:
        return _ast.parse(source)
    except (SyntaxError, TypeError):
        return None

def _model_calls(source, method):
    tree = _cell_tree(source)
    if tree is None:
        return []
    found = []
    for statement in _ast.walk(tree):
        if isinstance(statement, (_ast.Assign, _ast.AnnAssign, _ast.Expr)):
            call = statement.value
            if (isinstance(call, _ast.Call) and isinstance(call.func, _ast.Attribute)
                    and call.func.attr == method and isinstance(call.func.value, _ast.Name)):
                targets = (statement.targets if isinstance(statement, _ast.Assign)
                           else [statement.target] if isinstance(statement, _ast.AnnAssign) else [])
                names = [t.id for t in targets if isinstance(t, _ast.Name)]
                found.append((call.func.value.id, names, call))
    return found

def _safe_fit_args(call, namespace=None):
    result = {}
    for arg in call.keywords:
        if arg.arg not in {"batch_size", "epochs", "initial_epoch", "validation_split"}:
            continue
        if isinstance(arg.value, _ast.Constant) and isinstance(arg.value.value, (int, float)):
            result[arg.arg] = arg.value.value
        elif namespace is not None and isinstance(arg.value, _ast.Name):
            value = namespace.get(arg.value.id)
            if isinstance(value, (int, float)):
                result[arg.arg] = value
    return result

def _enable_cell_tracking(shell):
    if id(shell) in _TRACKING_SHELLS:
        return
    _TRACKING_SHELLS.add(id(shell))
    pending = {}
    def pre(info):
        fits = _model_calls(info.raw_cell, "fit")
        pending.clear()
        if fits:
            pending.update(start=_time.perf_counter(), fits=[
                (model_name, history_names, _safe_fit_args(call, shell.user_ns))
                 for model_name, history_names, call in fits])
    def post(result):
        if not pending or result.error_before_exec or result.error_in_exec:
            pending.clear()
            return
        seconds = _time.perf_counter() - pending["start"]
        for model_name, history_names, args in pending["fits"]:
            model = shell.user_ns.get(model_name)
            hist = next((shell.user_ns.get(k) for k in history_names
                         if hasattr(shell.user_ns.get(k), "history")), None)
            if hist is None:
                hist = getattr(model, "history", None)
            if hist is not None:
                # A new History object means a new run; do not reuse old timings.
                _TRACKED_CELLS[id(hist)] = (hist, seconds, args)
        pending.clear()
    shell.events.register("pre_run_cell", pre)
    shell.events.register("post_run_cell", post)

def _infer_kind(model):
    value = getattr(model, "loss", None)
    name = str(value if isinstance(value, str) else getattr(value, "name", "")).lower()
    if "crossentropy" in name or "cross_entropy" in name or "hinge" in name:
        return "Classification"
    if any(x in name for x in ("mse", "mae", "mean_squared", "mean_absolute", "huber", "logcosh", "mape")):
        return "Regression"
    return "Other"

def _latest_fit(shell, model, hist):
    candidates = []
    for cell_no, source in enumerate(shell.user_ns.get("In", [])):
        for model_name, history_names, call in _model_calls(source, "fit"):
            if shell.user_ns.get(model_name) is model:
                candidates.append((cell_no, model_name, history_names, call))
    if not candidates:
        return None
    return candidates[-1]

def _evaluated_metrics(shell, model, fit):
    if fit is None:
        return None
    results = None
    for source in shell.user_ns.get("In", [])[fit[0]+1:]:
        for model_name, names, _ in _model_calls(source, "evaluate"):
            if shell.user_ns.get(model_name) is model:
                for name in names:
                    if name in shell.user_ns:
                        results = shell.user_ns[name]
    if hasattr(results, "items"):
        return _metrics(results)
    if not isinstance(results, (list, tuple)):
        return None
    # Keras 3 can expose 'compile_metrics' as one container. Expand confirmed
    # metric objects instead of guessing results[1] is always accuracy.
    names = []
    for m in getattr(model, "metrics", []):
        if getattr(m, "name", None) == "compile_metrics":
            names.extend(getattr(x, "name", "") for x in getattr(m, "metrics", []))
        else:
            names.append(getattr(m, "name", ""))
    if len(names) != len(results) or not all(names):
        names = list(getattr(model, "metrics_names", []))
    if len(names) != len(results) or "compile_metrics" in names or not all(names):
        return None
    return _metrics(dict(zip(names, results)))


_PRE_HEADING = re.compile(r"^\s*#{1,6}\s*(?:data[\s_-]+)?pre[\s_-]*processing\b", re.I)
_PRE_END = re.compile(r"^\s*#{1,6}\s*(?:end[\s_-]*pre[\s_-]*processing|model\b|training\b|evaluation\b|results\b|prediction\b|visuali[sz]ation\b)", re.I)

def _preprocessing_boundary(source):
    if _PRE_END.search(source.splitlines()[0] if source.splitlines() else ""):
        return True
    if _model_calls(source, "fit") or _model_calls(source, "compile") or _model_calls(source, "evaluate"):
        return True
    tree = _cell_tree(source)
    return tree is not None and any(
        isinstance(node, _ast.Call) and
        ((isinstance(node.func, _ast.Attribute) and node.func.attr in {"Sequential", "Model"}) or
         (isinstance(node.func, _ast.Name) and node.func.id in {"Sequential", "Model"}))
        for node in _ast.walk(tree))

def _preprocessing_summary(shell, fit, notebook_path=None):
    """Record code attempts made before fit, not inferred preprocessing outcomes."""
    if fit is None:
        return ""
    inputs = shell.user_ns.get("In", [])
    end = min(fit[0], len(inputs))
    attempts = {}
    active = False
    for i, source in enumerate(inputs[:end]):
        if not isinstance(source, str) or not source.strip():
            continue
        first = source.splitlines()[0]
        if _PRE_HEADING.match(first):
            active = True
            attempts.clear()
            source = "\n".join(source.splitlines()[1:])
        elif active and _preprocessing_boundary(source):
            active = False
        if active and source.strip():
            attempts[i] = source

    # Markdown headings are not executed; use only a saved notebook whose fit
    # cell matches this live kernel, and match every cell's execution count and
    # source against the kernel input history before including it.
    try:
        paths = [Path(notebook_path).expanduser()] if notebook_path else sorted(Path.cwd().glob("*.ipynb"))
        matching = []
        for path in paths:
            try:
                cells = json.loads(path.read_text(encoding="utf-8")).get("cells", [])
                if any(c.get("cell_type") == "code" and c.get("execution_count") == fit[0] and
                       "".join(c.get("source", [])).strip() == inputs[fit[0]].strip() for c in cells):
                    matching.append(cells)
            except (OSError, ValueError, TypeError, IndexError):
                continue
        if len(matching) == 1:
            active = False
            level = 0
            for cell in matching[0]:
                source = "".join(cell.get("source", []))
                if cell.get("cell_type") == "markdown":
                    headings = re.findall(r"^\s*(#{1,6})\s+(.+)$", source, re.M)
                    for marker, title in headings:
                        if _PRE_HEADING.match(marker + " " + title):
                            active, level = True, len(marker)
                        elif active and len(marker) <= level:
                            active = False
                    continue
                if cell.get("cell_type") != "code":
                    continue
                i = cell.get("execution_count")
                if active and _preprocessing_boundary(source):
                    active = False
                if active and isinstance(i, int) and 0 < i < end and source.strip() == inputs[i].strip():
                    attempts.setdefault(i, source)
    except (OSError, ValueError, TypeError):
        pass

    # Keep concise source-backed attempts with the original operation or
    # comment, not inferred success/results; no code is executed here.
    blocks = []
    for _, source in sorted(attempts.items()):
        lines = [line.strip() for line in source.splitlines() if line.strip()]
        label = next((line.lstrip("# ").strip() for line in lines if line.startswith("#")), "")
        code = " ".join(line for line in lines if not line.startswith("#"))
        if not code and not label:
            continue
        if code:
            code = code[:220] + ("…" if len(code) > 220 else "")
        blocks.append((label[:100] + (" — " if code else "") if label else "") + code)
    text = "\n".join("• " + block for block in blocks)
    return text[:2999] + ("…" if len(text) > 2999 else "")


def classification_diagnostics(y_true, y_score, *, class_names=None):
    """Make a confusion matrix and ROC from actual labels and model scores.
    Binary sigmoid probabilities use a 0.5 threshold; multiclass uses argmax.
    Multiclass ROC is micro-averaged one-vs-rest. No training is performed.
    """
    import numpy as np
    from sklearn.metrics import confusion_matrix, roc_curve, auc
    truth = np.asarray(y_true)
    scores = np.asarray(y_score, dtype=float)
    if scores.ndim == 2 and scores.shape[1] == 1:
        scores = scores[:, 0]
    if truth.ndim == 2 and truth.shape[1] == 1:
        truth = truth[:, 0]
    if scores.ndim not in (1, 2) or not scores.size or len(scores) > 100000 or not np.isfinite(scores).all():
        raise ValueError("Unsupported classification score shape")
    nclasses = scores.shape[1] if scores.ndim == 2 else 2
    if not 2 <= nclasses <= 20:
        raise ValueError("Confusion matrix supports 2–20 classes")
    if truth.ndim == 2 and truth.shape[1] == nclasses:
        if not np.isin(truth,[0,1]).all() or not np.all(truth.sum(axis=1)==1):
            raise ValueError("Expected one-hot class labels")
        truth = truth.argmax(axis=1)
    if truth.ndim != 1 or len(truth) != len(scores) or not np.isin(truth, np.arange(nclasses)).all():
        raise ValueError("Expected integer class IDs aligned to prediction scores")
    truth = truth.astype(int)
    labels = list(range(nclasses))
    names = [str(x) for x in class_names] if class_names is not None else [str(x) for x in labels]
    if len(names) != nclasses:
        raise ValueError("Class labels must match model output order")
    if scores.ndim == 1:
        if (scores < 0).any() or (scores > 1).any():
            raise ValueError("Binary scalar scores must be probabilities; supply sigmoid probabilities")
        predicted = (scores >= .5).astype(int)
    else:
        predicted = scores.argmax(axis=1)
    result = {"confusion_matrix": {"labels": names,
              "counts": confusion_matrix(truth,predicted,labels=labels).tolist()}}
    if len(np.unique(truth)) < 2:
        return result
    if scores.ndim == 1:
        actual, ranking, method = truth, scores, "Binary · positive class " + names[1]
    elif nclasses == 2:
        if (scores < 0).any() or (scores > 1).any() or not np.allclose(scores.sum(axis=1),1,atol=.001):
            return result
        actual, ranking, method = truth, scores[:,1], "Binary · positive class " + names[1]
    else:
        if (scores < 0).any() or (scores > 1).any() or not np.allclose(scores.sum(axis=1),1,atol=.001):
            return result
        actual, ranking, method = np.eye(nclasses)[truth].ravel(), scores.ravel(), "Micro-average · one-vs-rest"
    fpr,tpr,_ = roc_curve(actual,ranking)
    area = float(auc(fpr,tpr))
    if len(fpr)>1500:
        idx = np.unique(np.linspace(0,len(fpr)-1,1500,dtype=int))
        fpr,tpr=fpr[idx],tpr[idx]
        method += " · sampled display"
    result["roc"]={"fpr":fpr.tolist(),"tpr":tpr.tolist(),"auc":area,"method":method}
    return result

def _test_evaluation_inputs(shell, model, fit):
    """Use simple explicit test-named arguments from an evaluation after fit."""
    if fit is None:
        return None
    result=None
    for source in shell.user_ns.get("In", [])[fit[0]+1:]:
        for name, _, call in _model_calls(source, "evaluate"):
            if shell.user_ns.get(name) is not model:
                continue
            args = {k.arg:k.value for k in call.keywords}
            x = call.args[0] if len(call.args)>0 else args.get("x")
            y = call.args[1] if len(call.args)>1 else args.get("y")
            if isinstance(x,_ast.Name) and isinstance(y,_ast.Name) and "test" in x.id.lower() and "test" in y.id.lower():
                result=(shell.user_ns.get(x.id),shell.user_ns.get(y.id))
            else:
                result=None
    return result if result is not None and all(x is not None for x in result) else None

def _capture_diagnostics(model, test_data, class_names=None):
    if test_data is None:
        return {}
    x,y = test_data
    try:
        if not 1<=len(y)<=100000:
            return {}
        return classification_diagnostics(y,model.predict(x,verbose=0),class_names=class_names)
    except Exception:
        # Optional diagnostics must never prevent saving the completed run.
        return {}

def save_button(dataset=None, *, kind=None, model=None, history=None, **overrides):
    """Display one persistent Save to LifeOS button in Jupyter.

    Execute once before training to capture fitting-cell time, then click after
    model.fit (and model.evaluate if desired). No training or evaluation is run
    by this helper. Dataset name defaults to your current notebook folder.
    Explicit model/history/kind can be passed for nonstandard notebook names.
    """
    from IPython import get_ipython
    from IPython.display import display
    import ipywidgets as widgets
    shell = get_ipython()
    if shell is None:
        raise RuntimeError("Use save_button in a Jupyter notebook.")
    _enable_cell_tracking(shell)
    dataset_name = dataset or Path.cwd().name.replace("_", " ").replace("-", " ")
    button = widgets.Button(description="Save to LifeOS", button_style="success",
                            icon="check", tooltip="Record the latest completed run")
    message = widgets.Label(value="Click after training. No manual entry required.")
    saved = {}

    def clicked(_):
        try:
            ns = shell.user_ns
            h = history if history is not None else ns.get("history")
            m = model if model is not None else ns.get("model")
            if h is None and m is not None:
                h = getattr(m, "history", None)
            if m is None and h is not None:
                m = getattr(h, "model", None)
            if m is None or h is None or not getattr(h, "history", None):
                message.value = "No completed training found. Run model.fit first."
                return
            if getattr(h, "model", m) is not m:
                message.value = "The selected model and History do not match. Run the correct fit first."
                return
            latest_model_history = getattr(m, "history", None)
            if latest_model_history is not None and latest_model_history is not h:
                h = latest_model_history
            key = id(h)
            if key in saved and saved[key][0] is h:
                message.value = "This training run is already saved."
                return
            button.disabled = True
            fit = _latest_fit(shell, m, h)
            timing = _TRACKED_CELLS.get(id(h))
            args = (timing[2] if timing and timing[0] is h else
                    _safe_fit_args(fit[3]) if fit else {})
            info = dict(overrides)
            notebook_path = info.pop("notebook_path", None)
            if "preprocessing_attempts" not in info:
                info["preprocessing_attempts"] = _preprocessing_summary(shell, fit, notebook_path)
            if "batch_size" not in info and "batch_size" in args:
                info["batch_size"] = args["batch_size"]
            if "test_metrics" not in info:
                info["test_metrics"] = _evaluated_metrics(shell, m, fit)
            if "notes" not in info:
                info["notes"] = ""
            if timing and timing[0] is h:
                info["notes"] = (str(info["notes"]) + f"\nFit cell elapsed: {timing[1]:.2f} seconds").strip()
            if "validation_split" in args:
                info["notes"] = (str(info["notes"]) + f"\nValidation split: {args['validation_split']}").strip()
            chosen_kind = kind or _infer_kind(m)
            test_data = info.pop("test_data", None)
            class_names = info.pop("class_names", None)
            if chosen_kind == "Classification" and "diagnostics" not in info:
                info["diagnostics"] = _capture_diagnostics(m, test_data if test_data is not None else _test_evaluation_inputs(shell,m,fit),class_names)
            if chosen_kind == "Classification" and info.get("diagnostics",{}).get("roc"):
                roc=info["diagnostics"]["roc"]
                metric="roc_auc_micro" if roc["method"].startswith("Micro") else "roc_auc"
                metrics=dict(info.get("test_metrics") or {})
                metrics.setdefault(metric,roc["auc"])
                info["test_metrics"]=metrics
            info.setdefault("path", str(Path.cwd()))
            rid = log_run(dataset_name, model=m, history=h, kind=chosen_kind, **info)
            saved[key] = (h, rid)
            message.value = "Saved to LifeOS ✓ " + str(dataset_name)
        except Exception as exc:
            message.value = "Unable to save: " + str(exc)
        finally:
            button.disabled = False

    button.on_click(clicked)
    display(widgets.HBox([button, message]))
    return button
