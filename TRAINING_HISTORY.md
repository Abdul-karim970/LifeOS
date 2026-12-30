# Training History — quick use

Open LifeOS → Training History → + Dataset → + New run. Select up to four experiments to compare their validation metrics, hyperparameters, architecture and notes. Use “Add to workspace” to pin a live dataset summary to the active plan. It is also available in the plan drawer.

## From Jupyter

Your existing import cell includes the parent trainings folder. After your own training, use:

```python
from lifeos_tracker import log_run

log_run("Human Activity", model=model, history=history,
        kind="Classification", batch_size=32, seed=42,
        change="Changed hidden layer size",
        preprocessing="StandardScaler", features="Selected features")
```

Replace the dataset name, model/history variables and parameters with the ones you actually used. Optionally pass measured `train_metrics`, `validation_metrics`, and `test_metrics` as dictionaries. The default history metrics are the last epoch; if you use restored best weights, pass separately evaluated train and validation metrics for those weights. Avoid tuning on test metrics.

For regression, use `kind="Regression"`. The helper runs locally, even when LifeOS is closed; queued experiment summaries are imported when you next open it. No dataset or model weights are uploaded. The existing notebooks are unchanged.

### Notebook preprocessing capture

Start a code cell with `# Preprocessing` (case, spaces, hyphens and underscores are accepted). Code executed after that marker and before model setup, training, or `# End Preprocessing` is recorded as concise source-backed attempts when saving the run. A saved Markdown heading also works if the notebook is found and its execution counts and cell source match the current kernel. Use `notebook_path="your_notebook.ipynb"` with `save_button` if needed. The logger does not execute preprocessing or infer success from a comment. If you already imported the helper in a running kernel, reload it once and recreate the button:
```python
import importlib, lifeos_tracker
importlib.reload(lifeos_tracker)
lifeos_save = lifeos_tracker.save_button("Human Activity")
```

### Classification diagnostic plots

For a classification run, Save to LifeOS can calculate the confusion matrix and ROC curve from the test inputs and labels in a recorded `model.evaluate(X_test, y_test)` call after fitting. It performs prediction only when the save button is clicked; does not retrain or run notebook cells. Explicit test data or class names can also be provided: `save_button("Dataset", test_data=(X_test, y_test), class_names=encoder.classes_)`. Call after evaluation, before changing the model or test arrays. Binary probabilities use 0.5 threshold, multiclass uses argmax and micro-averaged one-vs-rest ROC from probability scores. Unsupported or unavailable diagnostic inputs are omitted without preventing the experiment from saving. Reload the helper once in a previously running kernel.
