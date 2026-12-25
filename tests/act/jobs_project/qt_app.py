import sys

from PySide6.QtWidgets import QApplication, QCheckBox, QLabel, QLineEdit, QPushButton, QVBoxLayout, QWidget

app = QApplication(sys.argv)
window = QWidget()
window.setWindowTitle("Qt six")
box = QVBoxLayout(window)
title, loud, save, said = QLineEdit(), QCheckBox("Loud"), QPushButton("Save"), QLabel("Not saved")
title.setAccessibleName("Title")
save.clicked.connect(lambda: said.setText(f"Saved {title.text()} {loud.isChecked()}"))
for part in (title, loud, save, said):
    box.addWidget(part)
window.show()
app.exec()
