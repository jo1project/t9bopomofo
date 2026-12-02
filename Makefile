.PHONY: project test dict ngram

project:
	xcodegen generate

test:
	python3 Tests/test_engine_ref.py

dict:
	python3 Scripts/build-chewing-dict.py

ngram:
	python3 Scripts/build-ngram.py
